import sys, time, os, resource, torch
from PIL import Image
from hy3dgen.shapegen import Hunyuan3DDiTFlowMatchingPipeline, FloaterRemover, DegenerateFaceRemover
img, out = sys.argv[1], sys.argv[2]
repo = os.environ.get('HY_REPO','tencent/Hunyuan3D-2'); sub = os.environ.get('HY_SUB','hunyuan3d-dit-v2-0')
steps = int(os.environ.get('HY_STEPS','50')); octree=int(os.environ.get('HY_OCT','384')); seed=int(os.environ.get('HY_SEED','1234'))
t0=time.time()
p = Hunyuan3DDiTFlowMatchingPipeline.from_pretrained(repo, subfolder=sub, device='mps', dtype=torch.float16)
t1=time.time()
mesh = p(image=Image.open(img).convert('RGBA'), num_inference_steps=steps, octree_resolution=octree, generator=torch.manual_seed(seed), num_chunks=20000)[0]
mesh = FloaterRemover()(mesh); mesh = DegenerateFaceRemover()(mesh)
mesh.export(out)
t2=time.time()
print(f'RESULT load={t1-t0:.0f}s gen={t2-t1:.0f}s faces={len(mesh.faces)} verts={len(mesh.vertices)} '
      f'maxrss={resource.getrusage(resource.RUSAGE_SELF).ru_maxrss/1e9:.1f}GB mps_drv={torch.mps.driver_allocated_memory()/1e9:.1f}GB')
