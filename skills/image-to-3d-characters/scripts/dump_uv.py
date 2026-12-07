import bpy, numpy as np, sys
d = sys.argv[sys.argv.index('--')+1]
me = bpy.data.objects['HIGH'].data
for n in ('p_front', 'p_left', 'p_back'):
    uv = np.zeros(len(me.loops)*2); me.uv_layers[n].data.foreach_get('uv', uv); np.save(f'{d}/{n}.npy', uv.reshape(-1, 2))
