'use strict';

// Godot 4.7.2 Web (Emscripten 4.0.20). The generated binding pads each
// GL array all the way to one shared, ever increasing integer. Immediate
// 2D drawing frees its buffers but retains millions of padding slots.
// Background: https://github.com/emscripten-core/emscripten/issues/22425
// Run once after exporting, before validating and archiving the Web build.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const allocate = 'getNewId:table=>{var ret=GL.counter++;for(var i=table.length;i<ret;i++){table[i]=null}return ret}';

// A name cannot migrate to another table or be issued twice. Delay reuse
// by 4096 more frees of the same type, including when a whole batch is
// destroyed together. Keep the original allocator for all fresh names.
const pool = [
  'wokRelease:(table,id)=>{',
  'if(!id||!table[id])return;',
  'table[id]=null;',
  'const q=table.wokFree||(table.wokFree={head:0,ids:[]});',
  'q.ids.push(id)},',
  'getNewId:table=>{',
  'const q=table.wokFree;',
  'if(q&&q.ids.length-q.head>4096){',
  'const id=q.ids[q.head++];',
  'if(q.head>=4096){q.ids=q.ids.slice(q.head);q.head=0}',
  'return id}',
  allocate.slice('getNewId:table=>{'.length),
].join('');
const changes = [
  [allocate,pool],
  ...['buffers','vaos','syncs'].map(name=>['GL.'+name+'[id]=null','GL.wokRelease(GL.'+name+',id)']),
];

function prepare(original) {
  let js = original;
  if (!js.includes(pool)) {
    // Don't partially rewrite an unknown engine or a different build.
    for (const [from,to] of changes) {
      assert.equal(js.split(from).length,2,'Unexpected Web binding: '+from);
      assert.ok(!js.includes(to),'Partially updated Web binding');
      js=js.replace(from,to);
    }
  }
  for (const [,to] of changes) assert.equal(js.split(to).length,2,'Missing Web binding: '+to);
  new vm.Script(js);
  return js;
}

function selfTest() {
  // Only evaluate the allocator literal above. Never execute the export.
  const gl = vm.runInNewContext('const GL={counter:1,'+pool+'};GL');
  const a=[],b=[],live=new Set();
  const make=table=>{
    const id=gl.getNewId(table);
    assert.ok(id>0 && !table[id] && !live.has(id));
    live.add(id);
    table[id]={};
    return id;
  };
  const hold=make(a);
  const release=(table,id)=>{
    assert.ok(live.delete(id));
    gl.wokRelease(table,id);
    gl.wokRelease(table,id);
    gl.wokRelease(table,0);
    assert.equal(table[id],null);
  };
  const first=make(a);
  release(a,first);
  for(let i=0;i<4096;i++) {
    const id=make(a);
    assert.notEqual(id,first);
    release(a,id);
  }
  assert.equal(make(a),first);
  for(let i=0;i<128;i++) {
    const rows=Array.from({length:500},(_,j)=>[j%2?a:b]);
    for(const pair of rows) pair.push(make(pair[0]));
    for(const [table,id] of rows) release(table,id);
  }
  assert.equal(live.size,2);
  assert.ok(a[hold] && a[first] && !b[hold] && !b[first]);
  assert.ok(gl.counter<8800);
  console.log('Allocation check OK. Names issued',gl.counter-1);
}

if (require.main===module) {
  selfTest();
  const project=fs.realpathSync(path.join(__dirname,'..'));
  const dir=process.argv.find(a=>a.startsWith('--dir='));
  if (!dir && process.argv.includes('--self-test')) process.exit(0);
  const root=fs.realpathSync(path.resolve(project,dir?dir.slice(6):'build/web'));
  assert.ok(root.startsWith(project+path.sep),'Export must be inside the project');
  const file=path.join(root,'index.js');
  assert.ok(!fs.lstatSync(file).isSymbolicLink() && fs.realpathSync(file)===file);
  assert.ok(fs.statSync(path.join(root,'index.wasm')).size>0 && fs.statSync(path.join(root,'index.pck')).size>0);
  const original=fs.readFileSync(file,'utf8');
  const js=prepare(original);
  if(process.argv.includes('--check'))assert.equal(js===original,true,'Run tools/finalize_web.cjs before packaging');
  if(js!==original)fs.writeFileSync(file,js);
  console.log(js===original?'Web binding verified.':'Web binding updated.');
}
