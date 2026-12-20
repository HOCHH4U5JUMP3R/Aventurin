const {chromium}=require('playwright');const fs=require('fs');const path=require('path');
const dir=process.argv[2]; // folder holding jobs.json
const jobs=JSON.parse(fs.readFileSync(path.join(dir,'jobs.json')));
(async()=>{const b=await chromium.launch();const p=await b.newPage();
for(const [n,svg] of Object.entries(jobs)){const m=svg.match(/width="(\d+)" height="(\d+)"/);const w=+m[1],h=+m[2];
await p.setViewportSize({width:w,height:h});await p.setContent(`<html><body style="margin:0;background:transparent">${svg}</body></html>`);
await p.screenshot({path:path.join(dir,n),omitBackground:true,clip:{x:0,y:0,width:w,height:h}});}
await b.close();})();
