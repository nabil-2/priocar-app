// Exercise the exact packaged fragment shader on every lens layout. This is
// an offline graphics test, independent of any physical vehicle connection.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { chromium } = require(process.env.PW || 'playwright');
const assets = path.resolve(__dirname, '../../android/app/src/main/assets/garage');
const shader = ext => fs.readFileSync(path.join(assets,'body.' + ext), 'utf8');

function checkLights({data, id, vs, fs}) {
  const size = 640;
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size;
  const model = vehicleStudio(canvas,vs,fs);
  model.load(Uint8Array.from(atob(data), c=>c.charCodeAt(0)),id);
  const gl = canvas.getContext('webgl');
  function render(yaw,mask,night=0,tilt=72,powers=null,extent=night?2.45:1) {
    model.draw(yaw,tilt,night,.105,0,mask,extent,powers);
    const bytes = new Uint8Array(size*size*4);
    gl.readPixels(0,0,size,size,gl.RGBA,gl.UNSIGNED_BYTE,bytes);
    if (gl.getError() !== gl.NO_ERROR) throw Error(id + ' WebGL draw failed');
    return bytes;
  }
  const counts = [];
  for (const [yaw,masks] of [[0,[1,2,4]],[180,[8]]]) {
    const off = render(yaw,0);
    for(const mask of masks) {
      let left = 0, right = 0;
      const on = render(yaw,mask);
      for(let i=0;i<off.length;i+=4) {
        const delta = Math.abs(on[i]-off[i])+Math.abs(on[i+1]-off[i+1])+Math.abs(on[i+2]-off[i+2]);
        if(delta>12) {
          if((i/4)%size < size/2) left++; else right++;
        }
      }
      counts.push([left,right]);
    }
    const restored = render(yaw,0);
    if (!restored.every((v,i)=>v===off[i])) throw Error(id + ' lights did not reset');
  }
  // Sample the projected ground outside the body. The defaults must
  // produce dipped lamps and tail markers, never invented braking.
  const dark = render(0,16,1,15);
  const preview = render(0,0,1,15);
  const dipped = render(0,24,1,15);
  const brake = render(0,28,1,15);
  // A speed-derived brake leaves the measured-lamps bit clear. It must
  // brighten the rear exactly like measured braking with the beams on.
  const inferred = render(0,4,1,15);
  if (!inferred.every((v,i)=>v===brake[i])) throw Error(id + ' inferred brake mismatch');
  const turn = render(0,25,1,15);
  if (!preview.every((v,i)=>v===dipped[i])) throw Error(id + ' night fallback mismatch');
  const mid = render(0,16,1,15,[.5,0,.5,1]);
  const close = render(146,31,1,56,null,1.75);
  let white=0, red=0, strong=0, amber=0, rampAmber=0, rampRed=0;
  for(let i=0;i<dark.length;i+=4) {
    const x=(i/4)%size, y=Math.floor(i/4/size);
    if(y>size*.70 && dipped[i+2]>dark[i+2]+26) white++;
    if(y<size*.30 && dipped[i]>dark[i]+15) red++;
    if(y<size*.30 && brake[i]>dipped[i]+18) strong++;
    if(x<size/2 && turn[i]>dipped[i]+25 && turn[i+1]>dipped[i+1]+8) amber++;
    if(x<size/2 && y>size*.6 && mid[i]>dipped[i]+6 && mid[i]<turn[i]-6) rampAmber++;
    if(x>size/2 && y<size*.30 && mid[i]>dipped[i]+6 && mid[i]<brake[i]-6) rampRed++;
    if((x===0 || x===size-1 || y===0 || y===size-1) && Math.max(brake[i+3],close[i+3])>3) {
      throw Error(id + ' ground illumination clips against the texture');
    }
  }
  const spill=[white,red,strong,amber,rampAmber,rampRed];
  if(Math.min(...spill)<75) throw Error(id+' missing spill or fade '+spill);
  return counts;
}
(async()=>{
  const browser=await chromium.launch({args:['--enable-unsafe-swiftshader']});
  try {
    let bad = false;
    for(const filename of fs.readdirSync(assets).filter(s=>s.endsWith('.pcar'))) {
      const id = filename.slice(0,-5);
      const page = await browser.newPage();
      await page.addScriptTag({path:path.join(__dirname,'studio.js')});
      const data = zlib.gunzipSync(fs.readFileSync(path.join(assets,filename))).toString('base64');
      const counts=await page.evaluate(checkLights,{data,id,vs:shader('vert'),fs:shader('frag')});
      console.log(id,counts);
      const [left,right,brake,head]=counts;
      if(left[0]<5 || left[1] || right[0] || right[1]<5 || Math.min(...brake,...head)<5) bad = true;
      await page.close();
    }
    if (bad) throw Error('A lamp is missing or on the wrong side');
  } finally { await browser.close(); }
})().catch(err=>{console.error(err);process.exitCode=1;});
