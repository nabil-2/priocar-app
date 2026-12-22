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
  function load(bytes) {
    dims.fill(0);
    vertices = bytes.length/32;
    const floats = new Float32Array(bytes.buffer);
    for(let i=0;i<floats.length;i+=8){
      for(let j=0;j<3;j++)dims[j]=Math.max(dims[j],Math.abs(floats[i+j]));
    }
    dims[1]*=.91/2;
    gl.bindBuffer(gl.ARRAY_BUFFER,mesh);
    gl.bufferData(gl.ARRAY_BUFFER,bytes,gl.STATIC_DRAW);
  }
  function buffer(data) {
    const id=gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER,id);
    gl.bufferData(gl.ARRAY_BUFFER,data,gl.STATIC_DRAW);
    return id;
  }
  const u = name=>gl.getUniformLocation(program,name);
  const a = name=>gl.getAttribLocation(program,name);
  const attr = (name,n,offset,byte=false)=>{
    gl.enableVertexAttribArray(a(name));
    gl.vertexAttribPointer(a(name),n,byte?gl.UNSIGNED_BYTE:gl.FLOAT,byte,32,offset);
  };
  function draw(yaw,tilt,night) {
    gl.viewport(0,0,canvas.width,canvas.height);
    const rad=Math.PI/180;
    gl.uniform4f(u('orbit'),Math.cos(yaw*rad),Math.sin(yaw*rad),Math.cos(tilt*rad),Math.sin(tilt*rad));
    gl.uniform4f(u('bounds'),...dims,.815);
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
    if(gl.getError())throw Error('drawing mesh');
  }
  return {load,draw};
}
