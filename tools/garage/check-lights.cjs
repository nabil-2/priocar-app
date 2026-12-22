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
  model.load(Uint8Array.from(atob(data), c=>c.charCodeAt(0)));
  const gl = canvas.getContext('webgl');
  const program = gl.getParameter(gl.CURRENT_PROGRAM);
  gl.uniform1f(gl.getUniformLocation(program, 'lampLayout'), id === 'lc70' ? 1 : id === 'g63' ? 2 : 0);
  const lights = gl.getUniformLocation(program,'vehicleLights');
  function render(yaw,mask) {
    gl.uniform4f(lights,mask & 1,(mask>>1)&1,(mask>>2)&1,(mask>>3)&1);
    model.draw(yaw,72,0);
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
