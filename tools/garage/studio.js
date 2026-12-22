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
  const dims = [0,0,0];
  const axles = [null,null];
  function load(bytes) {
    dims.fill(0);
    vertices = bytes.length/32;
    axles.fill(null);
    const floats = new Float32Array(bytes.buffer,bytes.byteOffset,bytes.byteLength/4);
    for(let i=0;i<floats.length;i+=8){
      for(let j=0;j<3;j++)dims[j]=Math.max(dims[j],Math.abs(floats[i+j]));
      // Reserved hub vertices carry the axle centres in the same model frame.
      if(bytes[i*4+31]===128) {
        const z=floats[i+2];
        axles[z<0?0:1]=[floats[i+1],z];
      }
    }
    dims[1]*=.91/2;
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
  const uniforms = Object.fromEntries(['orbit','bounds','perspective','night','shadow','frontAxle','rearAxle']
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
  function draw(yaw,tilt,night,perspective=.105,distance=0) {
    gl.viewport(0,0,canvas.width,canvas.height);
    const rad=Math.PI/180;
    gl.uniform4f(u('orbit'),Math.cos(yaw*rad),Math.sin(yaw*rad),Math.cos(tilt*rad),Math.sin(tilt*rad));
    gl.uniform4f(u('bounds'),...dims,.815);
    roll('frontAxle',axles[0],distance);
    roll('rearAxle',axles[1],distance);
    gl.uniform1f(u('perspective'),perspective);
    gl.uniform1f(u('night'),night||0);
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
  }
  return {load,draw};
}
