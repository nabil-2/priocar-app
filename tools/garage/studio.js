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
  let vertices=0;
  let lenses=[];
  const dims = [0,0,0];
  const axles = [null,null];
  function load(bytes) {
    dims.fill(0);
    vertices = bytes.length/32;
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
      if(bytes[i*4+31]===128) {
        const z=floats[i+2];
        axles[z<0?0:1]=[floats[i+1],z];
      }
    }
    dims[1]*=.91/2;
    lenses=centres.filter(c=>c[3]).map(([x,y,z,n])=>[x/n,y/n,z/n]);
    gl.bindBuffer(gl.ARRAY_BUFFER,mesh);
    gl.bufferData(gl.ARRAY_BUFFER,bytes,gl.STATIC_DRAW);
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
  const uniforms = Object.fromEntries(['orbit','bounds','perspective','night','shadow','frontAxle','rearAxle','extent','lens','lampsKnown','vehicleLights','bodyColor']
    .map(name=>[name,gl.getUniformLocation(program,name)]));
  const attributes = Object.fromEntries(['position','normal','paint','finish']
    .map(name=>[name,gl.getAttribLocation(program,name)]));
  const u = name=>uniforms[name];
  const a = name=>attributes[name];
  const attr = (name,n,offset,byte=false)=>{
    gl.enableVertexAttribArray(a(name));
    gl.vertexAttribPointer(a(name),n,byte?gl.UNSIGNED_BYTE:gl.FLOAT,byte,32,offset);
  };
  function roll(name,axle,distance) {
    // Older unarticulated meshes can still be inspected at rest.
    if(!axle) return;
    const [radius,z]=axle;
    const angle=distance/radius;
    gl.uniform4f(u(name),radius,z,Math.cos(angle),Math.sin(angle));
  }
  // powers overrides the mask for continuous fades: left, right, brake, dipped (0..1).
  function draw(yaw,tilt,night,perspective=.105,distance=0,mask=0,extent=night?2.45:1,powers=null,paint=0) {
    gl.viewport(0,0,canvas.width,canvas.height);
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
    gl.drawArrays(gl.TRIANGLES,0,vertices);
    if(night && (powers || mask!==16)) {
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
