/* Windows graphics test: opens a window, makes a D3D11 device and presents
 * colour frames, then (if asked: scene.exe tri) a triangle with real shaders.
 * Progress goes to C:\scene.txt. */
#define COBJMACROS
#include <windows.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <stdio.h>
#include <string.h>

static HANDLE out;
static void say(const char *fmt, ...) {
    char b[400]; DWORD n; va_list ap;
    va_start(ap, fmt); vsnprintf(b, sizeof b - 1, fmt, ap); va_end(ap);
    strcat(b, "\n");
    WriteFile(out, b, strlen(b), &n, 0);
    FlushFileBuffers(out);
}
static LRESULT CALLBACK proc(HWND w, UINT m, WPARAM a, LPARAM b) { return DefWindowProcA(w, m, a, b); }
static double now(void) {
    LARGE_INTEGER t, f; QueryPerformanceCounter(&t); QueryPerformanceFrequency(&f);
    return (double)t.QuadPart / f.QuadPart;
}
static const char hlsl[] =
    "struct V{float4 p:SV_POSITION;float3 c:COLOR;};"
    "V vs(float3 p:POSITION,float3 c:COLOR){V o;o.p=float4(p,1);o.c=c;return o;}"
    "float4 ps(V i):SV_TARGET{return float4(i.c,1);}";
static const float verts[] = { 0, .6f, 0, 1, 0, 0,  .6f, -.6f, 0, 0, 1, 0,  -.6f, -.6f, 0, 0, 0, 1 };

#define TRY(what, x) do { HRESULT h_ = (x); say("%s: 0x%08lx", what, h_); if (FAILED(h_)) return 1; } while (0)

int main(int argc, char **argv) {
    int tri = argc > 1 && !strcmp(argv[1], "tri");
    out = CreateFileA("C:\\scene.txt", GENERIC_WRITE, FILE_SHARE_READ, 0, CREATE_ALWAYS, 0, 0);
    say("started");
    WNDCLASSA wc = { .lpfnWndProc = proc, .hInstance = GetModuleHandleA(0), .lpszClassName = "scene" };
    RegisterClassA(&wc);
    HWND w = CreateWindowExA(0, "scene", "scene", WS_POPUP | WS_VISIBLE, 0, 0, 1280, 720, 0, 0, wc.hInstance, 0);
    say("window: %p error %lu", w, GetLastError());
    if (!w) return 1;
    DXGI_SWAP_CHAIN_DESC sd = { .BufferCount = 2, .BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT, .OutputWindow = w,
                                .Windowed = TRUE, .SampleDesc.Count = 1 };
    sd.BufferDesc.Width = 1280; sd.BufferDesc.Height = 720; sd.BufferDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    ID3D11Device *d; ID3D11DeviceContext *c; IDXGISwapChain *s; D3D_FEATURE_LEVEL fl = 0;
    TRY("device and swapchain", D3D11CreateDeviceAndSwapChain(0, D3D_DRIVER_TYPE_HARDWARE, 0, 0, 0, 0, D3D11_SDK_VERSION, &sd, &s, &d, &fl, &c));
    say("feature level: 0x%x", fl);
    ID3D11Texture2D *bb; ID3D11RenderTargetView *rt;
    TRY("back buffer", IDXGISwapChain_GetBuffer(s, 0, &IID_ID3D11Texture2D, (void **)&bb));
    TRY("render target", ID3D11Device_CreateRenderTargetView(d, (ID3D11Resource *)bb, 0, &rt));
    if (tri) {
        ID3DBlob *vb, *pb, *err = 0; ID3D11VertexShader *vs; ID3D11PixelShader *ps; ID3D11InputLayout *il; ID3D11Buffer *b;
        TRY("compile vertex shader", D3DCompile(hlsl, sizeof hlsl - 1, 0, 0, 0, "vs", "vs_5_0", 0, 0, &vb, &err));
        TRY("compile pixel shader", D3DCompile(hlsl, sizeof hlsl - 1, 0, 0, 0, "ps", "ps_5_0", 0, 0, &pb, &err));
        void *vp = ID3D10Blob_GetBufferPointer(vb), *pp = ID3D10Blob_GetBufferPointer(pb);
        SIZE_T vn = ID3D10Blob_GetBufferSize(vb), pn = ID3D10Blob_GetBufferSize(pb);
        TRY("vertex shader", ID3D11Device_CreateVertexShader(d, vp, vn, 0, &vs));
        TRY("pixel shader", ID3D11Device_CreatePixelShader(d, pp, pn, 0, &ps));
        D3D11_INPUT_ELEMENT_DESC e[] = {
            { "POSITION", 0, DXGI_FORMAT_R32G32B32_FLOAT, 0, 0, D3D11_INPUT_PER_VERTEX_DATA, 0 },
            { "COLOR", 0, DXGI_FORMAT_R32G32B32_FLOAT, 0, 12, D3D11_INPUT_PER_VERTEX_DATA, 0 } };
        TRY("input layout", ID3D11Device_CreateInputLayout(d, e, 2, vp, vn, &il));
        D3D11_BUFFER_DESC bd = { sizeof verts, D3D11_USAGE_IMMUTABLE, D3D11_BIND_VERTEX_BUFFER };
        D3D11_SUBRESOURCE_DATA sr = { verts };
        TRY("vertex buffer", ID3D11Device_CreateBuffer(d, &bd, &sr, &b));
        UINT st = 24, of = 0; D3D11_VIEWPORT v = { 0, 0, 1280, 720, 0, 1 };
        ID3D11DeviceContext_IASetInputLayout(c, il);
        ID3D11DeviceContext_IASetPrimitiveTopology(c, D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        ID3D11DeviceContext_IASetVertexBuffers(c, 0, 1, &b, &st, &of);
        ID3D11DeviceContext_VSSetShader(c, vs, 0, 0);
        ID3D11DeviceContext_PSSetShader(c, ps, 0, 0);
        ID3D11DeviceContext_RSSetViewports(c, 1, &v);
    }
    for (int sync = 1; sync >= 0; sync--) {
        double t0 = now(), t = t0, last = t0, worst = 0;
        int n = 0; HRESULT hr = S_OK;
        while (t - t0 < 6 && SUCCEEDED(hr)) {
            MSG m;
            while (PeekMessageA(&m, 0, 0, 0, PM_REMOVE)) DispatchMessageA(&m);
            float k = (float)((t - t0) / 6), col[4] = { tri ? .1f : k, tri ? .15f : .3f, tri ? .2f : 1 - k, 1 };
            ID3D11DeviceContext_OMSetRenderTargets(c, 1, &rt, 0);
            ID3D11DeviceContext_ClearRenderTargetView(c, rt, col);
            if (tri) ID3D11DeviceContext_Draw(c, 3, 0);
            hr = IDXGISwapChain_Present(s, sync, 0);
            t = now(); if (n > 10 && t - last > worst) worst = t - last;
            last = t; n++;
        }
        say("%s: %d frames in %.2f s = %.1f fps, slowest frame %.1f ms, last result 0x%08lx",
            sync ? "vsync on" : "vsync off", n, t - t0, n / (t - t0), worst * 1000, hr);
    }
    say("done");
    return 0;
}
