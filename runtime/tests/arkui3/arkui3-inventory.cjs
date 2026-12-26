#!/usr/bin/env node
const fs = require('node:fs');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {createRequire} = require('node:module');
const [repo,sdk] = process.argv.slice(2);
const req=createRequire(path.join(sdk,'node_modules/@idlizer/ui2abc/dest/node_modules/@panda/sdk/driver/build_system/package.json'));
const yaml=req('js-yaml');
function files(dir){ if(!fs.existsSync(dir)) return []; return fs.readdirSync(dir,{withFileTypes:true}).flatMap(d=>d.isSymbolicLink()?[]:d.isDirectory()?files(path.join(dir,d.name)):d.name.endsWith('.ets')?[path.join(dir,d.name)]:[]); }
(async()=>{
 const config=JSON.parse(fs.readFileSync(path.join(repo,'.arkts_tool/package_config.json')));
 const result=[];
 for(const pkg of config.packages){
  const dir=pkg.rootUri.startsWith('file:')?new URL(pkg.rootUri).pathname:pkg.rootUri;
  // Koala is built as a dependency of the application targets.
  if(!dir.startsWith(path.join(repo,'arktsx')+path.sep))continue;
  const raw=yaml.load(fs.readFileSync(path.join(dir,'arkts.yml'),'utf8'));
  let targets=raw.targets||{lib:{}};
  if(raw.enableExpertMode){
   const mjs=path.join(dir,'smart-arkts.config.mjs'), json=path.join(dir,'smart-arkts.json');
   targets=fs.existsSync(mjs)?(await import(pathToFileURL(mjs))).default.targets:JSON.parse(fs.readFileSync(json)).targets;
  }else if(!raw.targets&&fs.existsSync(path.join(dir,'test')))targets.test={};
  const entries=[];
  const packageJson=path.join(dir,'package.json');
  if(fs.existsSync(packageJson))for(const [script,cmd] of Object.entries(JSON.parse(fs.readFileSync(packageJson)).scripts||{})){
   if(/test|ohos|android|macos/.test(script))continue;
   for(const m of cmd.matchAll(/arkts run\s+([^\s]+\.ets)/g))if(fs.existsSync(path.join(dir,m[1])))entries.push(m[1]);
  }
  for(const f of files(path.join(dir,'lib')))if(/\bfunction\s+main\s*\(/.test(fs.readFileSync(f,'utf8')))entries.push(path.relative(dir,f));
  const extras=[...new Set(entries.map(e=>e.split('/')[0]).filter(e=>e!=='lib'&&e!=='test'&&!targets[e]))];
  result.push({name:pkg.name,dir:path.relative(repo,dir),targets:Object.keys(targets),extras,entries:[...new Set(entries)],assets:fs.existsSync(path.join(dir,'assets')),native:fs.existsSync(path.join(dir,'platforms/linux/runner/main.cc'))});
 }
 console.log(JSON.stringify(result.sort((a,b)=>a.name.localeCompare(b.name)),null,2));
})().catch(e=>{console.error(e);process.exit(1)});
