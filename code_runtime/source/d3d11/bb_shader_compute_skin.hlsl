static const uint3 gl_WorkGroupSize = uint3(64u, 1u, 1u);

RWByteAddressBuffer block : register(u0);
ByteAddressBuffer frame : register(t0);
cbuffer Push : register(b0)
{
    uint push_rest : packoffset(c0);
    uint push_target : packoffset(c0.y);
    uint push_count : packoffset(c0.z);
    uint push_palette : packoffset(c0.w);
};


static uint3 gl_GlobalInvocationID;
struct SPIRV_Cross_Input
{
    uint3 gl_GlobalInvocationID : SV_DispatchThreadID;
};

float3 read3(uint at)
{
    return asfloat(uint3(block.Load(at * 4 + 0), block.Load((at + 1u) * 4 + 0), block.Load((at + 2u) * 4 + 0)));
}

uint encode_normal(float3 n)
{
    precise float _35 = abs(n.x) + abs(n.y);
    precise float _40 = _35 + abs(n.z);
    float l1 = _40;
    bool _45 = !(l1 > 1.0000000031710768509710513471353e-30f);
    bool _53;
    if (!_45)
    {
        _53 = !(l1 < 3.3999999521443642490773241379936e+38f);
    }
    else
    {
        _53 = _45;
    }
    if (_53)
    {
        return 32768u;
    }
    precise float _62 = n.x / l1;
    float px = _62;
    precise float _67 = n.y / l1;
    float py = _67;
    if (n.z < 0.0f)
    {
        precise float _78 = 1.0f - abs(py);
        precise float _83 = _78 * ((px >= 0.0f) ? 1.0f : (-1.0f));
        float fx = _83;
        precise float _87 = 1.0f - abs(px);
        precise float _91 = _87 * ((py >= 0.0f) ? 1.0f : (-1.0f));
        float fy = _91;
        px = fx;
        py = fy;
    }
    int cx = int(round(clamp(px, -1.0f, 1.0f) * 32767.0f));
    int cy = int(round(clamp(py, -1.0f, 1.0f) * 32767.0f));
    return (uint(cx) & 65535u) | (uint(cy) << uint(16));
}

void write_vertex(uint at, float3 position, float3 normal)
{
    block.Store(at * 4 + 0, asuint(position.x));
    block.Store((at + 1u) * 4 + 0, asuint(position.y));
    block.Store((at + 2u) * 4 + 0, asuint(position.z));
    float3 param = normal;
    block.Store((at + 3u) * 4 + 0, encode_normal(param));
}

void comp_main()
{
    uint v = gl_GlobalInvocationID.x;
    if (v >= push_count)
    {
        return;
    }
    uint at = push_rest + (v * 20u);
    uint param = at;
    float3 p = read3(param);
    uint param_1 = at + 3u;
    float3 n = read3(param_1);
    uint bones = block.Load((at + 6u) * 4 + 0);
    float3 moved = 0.0f.xxx;
    float3 moved_normal = 0.0f.xxx;
    uint _231;
    for (uint k = 0u; k < bones; k++)
    {
        uint pair = block.Load(((at + 7u) + (k / 2u)) * 4 + 0);
        if ((k & 1u) != 0u)
        {
            _231 = pair >> uint(16);
        }
        else
        {
            _231 = pair & 65535u;
        }
        uint bone = _231;
        float weight = asfloat(block.Load(((at + 11u) + k) * 4 + 0));
        uint m = push_palette + (bone * 4u);
        float3 c0 = asfloat(frame.Load4(m * 16 + 0)).xyz;
        float3 c1 = asfloat(frame.Load4((m + 1u) * 16 + 0)).xyz;
        float3 c2 = asfloat(frame.Load4((m + 2u) * 16 + 0)).xyz;
        float3 c3 = asfloat(frame.Load4((m + 3u) * 16 + 0)).xyz;
        precise float3 _290 = c0 * p.x;
        precise float3 _294 = c1 * p.y;
        precise float3 _295 = _290 + _294;
        precise float3 _299 = c2 * p.z;
        precise float3 _300 = _295 + _299;
        precise float3 _302 = _300 + c3;
        float3 _point = _302;
        precise float3 _307 = c0 * n.x;
        precise float3 _311 = c1 * n.y;
        precise float3 _312 = _307 + _311;
        precise float3 _316 = c2 * n.z;
        precise float3 _317 = _312 + _316;
        float3 direction = _317;
        precise float3 _321 = _point * weight;
        precise float3 _322 = moved + _321;
        moved = _322;
        precise float3 _326 = direction * weight;
        precise float3 _327 = moved_normal + _326;
        moved_normal = _327;
    }
    uint param_2 = push_target + (v * 8u);
    float3 param_3 = moved;
    float3 param_4 = moved_normal;
    write_vertex(param_2, param_3, param_4);
}

[numthreads(64, 1, 1)]
void main(SPIRV_Cross_Input stage_input)
{
    gl_GlobalInvocationID = stage_input.gl_GlobalInvocationID;
    comp_main();
}
