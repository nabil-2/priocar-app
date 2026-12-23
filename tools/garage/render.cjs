// Render the same vertices, camera and lighting as Android. Run with Node + Playwright.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { chromium } = require(process.env.PW || 'playwright');
const assets = path.resolve(__dirname, '../../android/app/src/main/assets/garage');
const shader = ext => fs.readFileSync(path.join(assets,'body.' + ext), 'utf8');

function render({id, data, roof, vs, fs, poses, length, thumbnail}) {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = length * 2;
  const vehicle=vehicleStudio(canvas,vs,fs);
  vehicle.load(Uint8Array.from(atob(data), c=>c.charCodeAt(0)),id,
    roof && Uint8Array.from(atob(roof), c=>c.charCodeAt(0)));
  return poses.map(pose=>{
    vehicle.draw(...pose);
    const out=document.createElement('canvas');
    out.width=length;out.height=thumbnail?196:length;
    const c=out.getContext('2d');
    c.imageSmoothingQuality='high';
    c.drawImage(canvas,0,(out.height-length)/2,length,length);
    return out.toDataURL(thumbnail?'image/webp':'image/png',.96).split(',')[1];
  });
}
async function main(){
  const thumbnail=!!process.env.THUMB;
  const catalog=thumbnail ? JSON.parse(require('node:child_process').execFileSync(
    'dart', [path.join(__dirname, 'paints.dart')], {encoding:'utf8'})) : null;
  const browser=await chromium.launch({args:['--enable-unsafe-swiftshader']});
  try {
    for(const id of process.argv.slice(2)){
      const page=await browser.newPage();
      await page.addScriptTag({path:path.join(__dirname,'studio.js')});
      const mesh=zlib.gunzipSync(fs.readFileSync(path.join(assets,id+'.pcar')));
      if(mesh.length%96 || mesh.length===0)throw Error('bad triangle count');
      const poses=thumbnail ? catalog[id].map(({rgb},i)=>[
        id==='lc70'?125:-125,72,0,.105,0,0,1,null,i===0?0:rgb
      ]) : JSON.parse(process.env.POSES || '[[-130,70],[45,65],[90,78],[0,16]]');
      const roof=id==='lc70' ? zlib.gunzipSync(fs.readFileSync(path.join(assets,'lc70-roof.a8z'))).toString('base64') : null;
      const result=await page.evaluate(render,{id,roof,vs:shader('vert'),fs:shader('frag'),data:mesh.toString('base64'),poses,
        length:thumbnail?256:Number(process.env.SIZE||512),thumbnail});
      result.forEach((v,i)=>fs.writeFileSync(path.join(process.env.OUT||'/tmp',thumbnail?catalog[id][i].image:id+'-'+i+'.png'),Buffer.from(v,'base64')));
      console.log(id,mesh.length/96,'triangles');
      await page.close();
    }
  }finally{await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});
