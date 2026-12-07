import sys, time, os, resource, torch
from PIL import Image
from hy3dgen.shapegen import Hunyuan3DDiTFlowMatchingPipeline, FloaterRemover, DegenerateFaceRemover
# usage: gen_shape_mv.py out.glb front=path left=path back=path [right=path]
out = sys.argv[1]; views = dict(a.split('=',1) for a in sys.argv[2:])
steps = int(os.environ.get('HY_STEPS','50')); octree=int(os.environ.get('HY_OCT','384')); seed=int(os.environ.get('HY_SEED','12345'))
t0=time.time()
p = Hunyuan3DDiTFlowMatchingPipeline.from_pretrained('tencent/Hunyuan3D-2mv', subfolder='hunyuan3d-dit-v2-mv', variant='fp16', device='mps', dtype=torch.float16)
t1=time.time()
imgs = {k: Image.open(v).convert('RGBA') for k,v in views.items()}
mesh = p(image=imgs, num_inference_steps=steps, octree_resolution=octree, num_chunks=20000, generator=torch.manual_seed(seed), output_type='trimesh')[0]
mesh = FloaterRemover()(mesh); mesh = DegenerateFaceRemover()(mesh)
mesh.export(out); t2=time.time()
print(f'RESULT load={t1-t0:.0f}s gen={t2-t1:.0f}s faces={len(mesh.faces)} verts={len(mesh.vertices)} maxrss={resource.getrusage(resource.RUSAGE_SELF).ru_maxrss/1e9:.1f}GB mps_drv={torch.mps.driver_allocated_memory()/1e9:.1f}GB', flush=True)
