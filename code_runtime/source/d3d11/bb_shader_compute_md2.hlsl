static const uint3 gl_WorkGroupSize = uint3(64u, 1u, 1u);

RWByteAddressBuffer block : register(u0);
cbuffer Push : register(b0)
{
    uint push_a : packoffset(c0);
    uint push_b : packoffset(c0.y);
    uint push_target : packoffset(c0.z);
    uint push_count : packoffset(c0.w);
    float push_blend : packoffset(c1);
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
    uint param = push_a + (v * 6u);
    float3 pa = read3(param);
    uint param_1 = (push_a + (v * 6u)) + 3u;
    float3 na = read3(param_1);
    uint param_2 = push_b + (v * 6u);
    float3 pb = read3(param_2);
    uint param_3 = (push_b + (v * 6u)) + 3u;
    float3 nb = read3(param_3);
    precise float3 _223 = pb - pa;
    precise float3 _228 = _223 * push_blend;
    precise float3 _230 = _228 + pa;
    float3 position = _230;
    precise float3 _234 = nb - na;
    precise float3 _237 = _234 * push_blend;
    precise float3 _239 = _237 + na;
    float3 normal = _239;
    precise float _245 = normal.x * normal.x;
    precise float _250 = normal.y * normal.y;
    precise float _251 = _245 + _250;
    precise float _256 = normal.z * normal.z;
    precise float _257 = _251 + _256;
    float _length = sqrt(_257);
    if (_length > 9.9999999600419720025001879548654e-13f)
    {
        precise float3 _267 = normal / _length.xxx;
        normal = _267;
    }
    uint param_4 = push_target + (v * 8u);
    float3 param_5 = position;
    float3 param_6 = normal;
    write_vertex(param_4, param_5, param_6);
}

[numthreads(64, 1, 1)]
void main(SPIRV_Cross_Input stage_input)
{
    gl_GlobalInvocationID = stage_input.gl_GlobalInvocationID;
    comp_main();
}
