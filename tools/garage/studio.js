// WebGL preview of the app's local vehicle mesh and materials.
function vehicleStudio(canvas,vs,fs){
  const gl = canvas.getContext('webgl', { alpha:true, antialias:true, preserveDrawingBuffer:true });
  if (!gl) throw Error('WebGL unavailable');
  const program = gl.createProgram();
  function attach(type, text) {
    const s = gl.createShader(type);
    gl.shaderSource(s,text);
    gl.compileShader(s);
    if(!gl.getShaderParameter(s,gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(s));
    gl.attachShader(program,s);
  }
  attach(gl.VERTEX_SHADER,vs);
  attach(gl.FRAGMENT_SHADER,fs);
  gl.bindAttribLocation(program,0,'position');
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program,gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);
  gl.enable(gl.DEPTH_TEST);
  const mesh=gl.createBuffer();
  const floor=buffer(new Float32Array([-1.5,0,-1.5,1.5,0,-1.5,-1.5,0,1.5,1.5,0,1.5]));
  let vertices=0, opaque=0;
  let lenses=[];
  const dims = [0,0,0];
  const axles = [null,null];
  let roofMask;
  function load(bytes, id='', roof) {
    gl.uniform1f(u('lampLayout'), id==='lc70' ? 1 : id==='g63' ? 2 : 0);
    if(bytes[31]===64) {
      const mount = new Float32Array(bytes.buffer,bytes.byteOffset,24);
      gl.uniform3f(u('sideHinges'),mount[0],mount[2],mount[10]);
      gl.uniform3f(u('tailHinge'),mount[16],mount[17],mount[18]);
      bytes=bytes.subarray(96);
    }
    dims.fill(0);
    opaque = vertices = bytes.length/32;
    axles.fill(null);
    const centres = [[0,0,0,0],[0,0,0,0]];
    const floats = new Float32Array(bytes.buffer,bytes.byteOffset,bytes.byteLength/4);
    for(let i=0;i<floats.length;i+=8){
      for(let j=0;j<3;j++)dims[j]=Math.max(dims[j],Math.abs(floats[i+j]));
      const x=Math.abs(floats[i]), y=floats[i+1], z=floats[i+2], b=i*4;
      if(x>.3 && y>.46 && bytes[b+29]>51 &&
          ((z< -1 && bytes[b+26]>229 && bytes[b+29]>153) || (z>1 && bytes[b+25]<51))) {
        const c = centres[z<0?0:1];
        c[0]+=x; c[1]+=y; c[2]+=z; c[3]++;
      }
      // Reserved hub vertices carry the axle centres in the same model frame.
      if((bytes[b+31]&240)===16 && opaque===vertices) opaque = i/8;
      if(bytes[i*4+31]===128) {
        const z=floats[i+2];
        axles[z<0?0:1]=[floats[i+1],z];
      }
    }
    dims[1]*=.91/2;
    if (id === 'lc70' && !roofMask) {
      if (roof?.length !== 1024*512) throw Error('Missing Land Cruiser roof print');
      roofMask=gl.createTexture();
      gl.activeTexture(gl.TEXTURE1);
      gl.bindTexture(gl.TEXTURE_2D,roofMask);
      gl.texImage2D(gl.TEXTURE_2D,0,gl.ALPHA,1024,512,0,gl.ALPHA,gl.UNSIGNED_BYTE,roof);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
      filter(roofMask);
      gl.uniform1i(u('roofMask'),1);
      gl.activeTexture(gl.TEXTURE0);
    }
    gl.uniform3fv(u('roofScale'),id==='lc70' ? dims : [0,0,0]);
    lenses=centres.filter(c=>c[3]).map(([x,y,z,n])=>[x/n,y/n,z/n]);
    gl.bindBuffer(gl.ARRAY_BUFFER,mesh);
    gl.bufferData(gl.ARRAY_BUFFER,bytes,gl.STATIC_DRAW);
    shadowKey=-1;
    if(gl.getError())throw Error("uploading mesh");
  }
  function buffer(data) {
    const id=gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER,id);
    gl.bufferData(gl.ARRAY_BUFFER,data,gl.STATIC_DRAW);
    return id;
  }
  // Cache GL locations. Reflection and error polling during drag can force
  // a round trip to the GPU process on every single frame.
  const uniforms = Object.fromEntries(['orbit','bounds','perspective','night','shadow','frontAxle','rearAxle','extent','lens','lampsKnown','vehicleLights','bodyColor','lampLayout','roofMask','roofScale','footprint','doorOpening','hatchOpening','sideHinges','tailHinge']
    .map(name=>[name,gl.getUniformLocation(program,name)]));
  const attributes = Object.fromEntries(['position','normal','paint','finish']
    .map(name=>[name,gl.getAttribLocation(program,name)]));
  const u = name=>uniforms[name];
  const a = name=>attributes[name];
  const attr = (name,n,offset,byte=false)=>{
    gl.enableVertexAttribArray(a(name));
    gl.vertexAttribPointer(a(name),n,byte?gl.UNSIGNED_BYTE:gl.FLOAT,byte,32,offset);
  };
  // Project once per model. The same ground texture follows the vehicle
  // through every camera angle, lighting change and wheel rotation.
  const raw=gl.createTexture(), shadowMap=gl.createTexture();
  const fb=gl.createFramebuffer(), depth=gl.createRenderbuffer();
  const mapWidth=256, mapHeight=512;
  let shadowKey=-1;
  gl.activeTexture(gl.TEXTURE0);
  gl.uniform1i(u('footprint'),0);
  for(const tex of [raw,shadowMap]) {
    gl.bindTexture(gl.TEXTURE_2D,tex);
    gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,mapWidth,mapHeight,0,gl.RGBA,gl.UNSIGNED_BYTE,null);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
  }
  gl.bindFramebuffer(gl.FRAMEBUFFER,fb);
  gl.bindRenderbuffer(gl.RENDERBUFFER,depth);
  gl.renderbufferStorage(gl.RENDERBUFFER,gl.DEPTH_COMPONENT16,mapWidth,mapHeight);
  gl.framebufferRenderbuffer(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.RENDERBUFFER,depth);
  gl.bindRenderbuffer(gl.RENDERBUFFER,null);
  function target(tex) {
    gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,tex,0);
  }
  target(raw);
  const supported=gl.checkFramebufferStatus(gl.FRAMEBUFFER)===gl.FRAMEBUFFER_COMPLETE;
  gl.bindFramebuffer(gl.FRAMEBUFFER,null);
  function filter(tex) {
    gl.bindTexture(gl.TEXTURE_2D,tex);
    gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);
  }
  function bakeShadow() {
    gl.bindFramebuffer(gl.FRAMEBUFFER,fb);
    target(raw);
    gl.viewport(0,0,mapWidth,mapHeight);
    gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
    gl.bindBuffer(gl.ARRAY_BUFFER,mesh);
    attr('position',3,0);
    attr('finish',4,28,true);
    gl.uniform1f(u('shadow'),3);
    gl.drawArrays(gl.TRIANGLES,0,vertices);
    gl.disable(gl.DEPTH_TEST);
    gl.colorMask(false,false,false,true);
    gl.uniform1f(u('shadow'),4);
    gl.drawArrays(gl.TRIANGLES,0,vertices);
    gl.colorMask(true,true,true,true);
    target(shadowMap);
    filter(raw);
    gl.uniform1f(u('shadow'),5);
    gl.disableVertexAttribArray(a('finish'));
    gl.bindBuffer(gl.ARRAY_BUFFER,floor);
    gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);
    gl.drawArrays(gl.TRIANGLE_STRIP,0,4);
    gl.bindFramebuffer(gl.FRAMEBUFFER,null);
    gl.enable(gl.DEPTH_TEST);
    filter(shadowMap);
  }

  function roll(name,axle,distance) {
    // Older unarticulated meshes can still be inspected at rest.
    if(!axle) return;
    const [radius,z]=axle;
    const angle=distance/radius;
    gl.uniform4f(u(name),radius,z,Math.cos(angle),Math.sin(angle));
  }
  // powers overrides the mask for continuous fades: left, right, brake, dipped (0..1).
  function draw(yaw,tilt,night,perspective=.105,distance=0,mask=0,extent=night?2.45:1,powers=null,paint=0,doors=[0,0,0,0,0],roofDetail=false) {
    const rad=Math.PI/180;
    gl.uniform4f(u('orbit'),Math.cos(yaw*rad),Math.sin(yaw*rad),Math.cos(tilt*rad),Math.sin(tilt*rad));
    gl.uniform4f(u('bounds'),...dims,.815);
    roll('frontAxle',axles[0],distance);
    roll('rearAxle',axles[1],distance);
    gl.uniform3f(u('bodyColor'), ((paint>>16)&255)/255, ((paint>>8)&255)/255, (paint&255)/255);
    gl.uniform1f(u('perspective'),perspective);
    gl.uniform1f(u('night'),night||0);
    gl.uniform1f(u('extent'),extent);
    gl.uniform1f(u('lampsKnown'),powers || (mask & 16) ? 1:0);
    if(powers) gl.uniform4f(u('vehicleLights'),...powers);
    else gl.uniform4f(u('vehicleLights'),mask & 1,(mask>>1)&1,(mask>>2)&1,(mask>>3)&1);
    // Three extra projections per swing at most. The final state is exact.
    gl.uniform4f(u('doorOpening'),doors[0],doors[1],doors[2],doors[3]);
    gl.uniform1f(u('hatchOpening'),doors[4]);
    let key=0;
    for(const angle of doors) {
      const bucket=angle<=0 ? 0 : angle>=1 ? 3 : angle<.5 ? 1 : 2;
      key=(key<<2) | bucket;
    }
    if(supported && key!==shadowKey) {
      bakeShadow();
      shadowKey=key;
    }
    if (roofDetail) {
      // From the left side Z points right. Centre the whole roof inscription
      // horizontally and leave the windscreen and spare wheel in view.
      const size=Math.min(canvas.width*2, ...gl.getParameter(gl.MAX_VIEWPORT_DIMS));
      const offset=(canvas.width-size)/2;
      gl.viewport(offset-size*.815*.706/(2*dims[2]),offset,size,size);
    } else gl.viewport(0,0,canvas.width,canvas.height);
    gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
    gl.uniform1f(u('shadow'),1);
    gl.bindBuffer(gl.ARRAY_BUFFER,floor);
    for(const k of ['normal','paint','finish'])gl.disableVertexAttribArray(a(k));
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);
    gl.drawArrays(gl.TRIANGLE_STRIP,0,4);
    gl.uniform1f(u('shadow'),0);
    gl.bindBuffer(gl.ARRAY_BUFFER,mesh);
    attr('position',3,0);attr('normal',3,12);attr('paint',4,24,true);attr('finish',4,28,true);
    gl.drawArrays(gl.TRIANGLES,0,opaque);
    if(opaque < vertices) {
      // The glass is convex and wound outwards, like the Android renderer.
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);
      gl.enable(gl.CULL_FACE);
      gl.cullFace(gl.FRONT);
      gl.drawArrays(gl.TRIANGLES,opaque,vertices-opaque);
      gl.cullFace(gl.BACK);
      gl.drawArrays(gl.TRIANGLES,opaque,vertices-opaque);
      gl.disable(gl.CULL_FACE);
      gl.disable(gl.BLEND);
    }
    if((night && (powers || mask!==16)) || (powers ? powers[2] > 0 : (mask & 4))) {
      gl.disable(gl.DEPTH_TEST);
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);
      gl.uniform1f(u('shadow'),2);
      gl.bindBuffer(gl.ARRAY_BUFFER,floor);
      for(const k of ['normal','paint','finish'])gl.disableVertexAttribArray(a(k));
      gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);
      for(const [x,y,z] of lenses) for(const side of [-1,1]) {
        gl.uniform3f(u('lens'),x*side,y,z);
        gl.drawArrays(gl.TRIANGLE_STRIP,0,4);
      }
      gl.disable(gl.BLEND);
      gl.enable(gl.DEPTH_TEST);
    }
  }
  return {load,draw};
}
