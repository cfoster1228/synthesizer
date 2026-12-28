/* Godot's side of the sound engine: two classes, written straight against
 * Godot's plug-in interface so nothing else is needed to build them.
 *
 *   SprocketCore      one engine. cmd() asks it to do something, put() hands it
 *                     a list of numbers, fetch() gets one back, pcm() renders
 *                     finished sound for a file.
 *   SprocketPlayback  what Godot's own mixer plays, on computers and on phones
 *                     without the fast sound path. */
#include "../godot/gdextension_interface.h"
#include "sprocket.h"
#include <stdlib.h>
#include <string.h>

typedef struct { uint64_t opaque[1]; } name_t;          /* StringName */
typedef struct { uint64_t opaque[1]; } string_t;        /* String */
typedef struct { uint64_t opaque[2]; } packed_t;        /* any Packed...Array */

static GDExtensionClassLibraryPtr library;
static struct {
    GDExtensionInterfaceStringNameNewWithLatin1Chars name_new;
    GDExtensionInterfaceStringNewWithUtf8Chars string_new;
    GDExtensionInterfaceClassdbRegisterExtensionClass4 register_class;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
    GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
    GDExtensionInterfaceClassdbConstructObject construct;
    GDExtensionInterfaceObjectSetInstance set_instance;
    GDExtensionInterfacePackedFloat32ArrayOperatorIndex f32_at;
    GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst f32_at_const;
    GDExtensionInterfacePackedByteArrayOperatorIndex byte_at;
    GDExtensionVariantFromTypeConstructorFunc from_float, from_f32, from_bytes;
    GDExtensionTypeFromVariantConstructorFunc to_int, to_float, to_f32;
    GDExtensionPtrConstructor f32_new, bytes_new;
    GDExtensionPtrDestructor f32_free, bytes_free, name_free, string_free;
    GDExtensionPtrBuiltInMethod f32_size, f32_resize, bytes_resize;
} gd;

static name_t n_core, n_refcounted, n_playback, n_resampled, n_empty;
static name_t v_mix, v_rate, v_start, v_stop, v_playing, v_loops, v_position, v_seek;
static string_t s_empty;

static engine_t *current;       /* the engine the sound card listens to */

static int64_t f32_size(const void *a)
{
    int64_t n = 0;
    gd.f32_size((void *)a, NULL, &n, 0);
    return n;
}
static void f32_resize(void *a, int64_t n)
{
    int64_t err;
    const void *args[1] = {&n};
    gd.f32_resize(a, args, &err, 1);
}

/* ------------------------------------------------------------ SprocketCore */

typedef struct { engine_t *e; } core_t;

static GDExtensionObjectPtr core_create(void *userdata, GDExtensionBool notify)
{
    GDExtensionObjectPtr o = gd.construct(&n_refcounted);
    core_t *c = calloc(1, sizeof *c);
    (void)userdata;
    (void)notify;
    c->e = engine_new();
    current = c->e;
    gd.set_instance(o, &n_core, c);
    return o;
}
static void core_free(void *userdata, GDExtensionClassInstancePtr p)
{
    core_t *c = p;
    (void)userdata;
    if (!c)
        return;
    if (current == c->e) {
        android_audio_close();
        current = NULL;
    }
    engine_free(c->e);
    free(c);
}

static void do_fetch(core_t *c, const int64_t *a, void *arr)
{
    int op = (int)a[0], n = engine_fetch(c->e, op, (int)a[1], (int)a[2], (int)a[3], (int)a[4], NULL);
    float *p;
    if (n <= 0)
        return;
    f32_resize(arr, n);
    p = gd.f32_at(arr, 0);
    if (op == GET_TRACK)                /* a take may be growing while we copy it */
        engine_fetch(c->e, op, (int)a[1], n / CHUNK, 0, 0, p);
    else if (op == GET_FX_LANE)
        engine_fetch(c->e, op, 0, 0, n, 0, p);
    else
        engine_fetch(c->e, op, (int)a[1], (int)a[2], (int)a[3], (int)a[4], p);
}
static void do_put(core_t *c, int64_t op, int64_t index, const void *arr)
{
    int64_t n = f32_size(arr);
    static const float none[1];
    engine_put(c->e, (int)op, (int)index, n > 0 ? gd.f32_at_const(arr, 0) : none, (int)n);
}
static void do_pcm(core_t *c, int64_t blocks, void *arr)
{
    int64_t n = blocks * BLOCK * 4, err;
    const void *args[1] = {&n};
    if (blocks <= 0)
        return;
    gd.bytes_resize(arr, args, &err, 1);
    engine_export_pcm(c->e, (int16_t *)gd.byte_at(arr, 0), (int)blocks);
}

enum { M_CMD, M_PUT, M_FETCH, M_PCM };

static void core_call(void *which, GDExtensionClassInstancePtr p, const GDExtensionConstVariantPtr *args, GDExtensionInt argc,
                      GDExtensionVariantPtr ret, GDExtensionCallError *err)
{
    static const int WANTS[4] = {5, 3, 5, 1};
    int m = (int)(intptr_t)which, i;
    core_t *c = p;
    double x[4] = {0};
    int64_t n[5] = {0};
    packed_t arr;
    if (argc < WANTS[m]) {
        err->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
        err->expected = WANTS[m];
        return;
    }
    err->error = GDEXTENSION_CALL_OK;
    switch (m) {
    case M_CMD: {
        double out;
        gd.to_int(&n[0], (GDExtensionVariantPtr)args[0]);
        for (i = 0; i < 4; i++)
            gd.to_float(&x[i], (GDExtensionVariantPtr)args[1 + i]);
        out = engine_cmd(c->e, (int)n[0], x[0], x[1], x[2], x[3]);
        gd.from_float(ret, &out);
        break;
    }
    case M_PUT:
        gd.to_int(&n[0], (GDExtensionVariantPtr)args[0]);
        gd.to_int(&n[1], (GDExtensionVariantPtr)args[1]);
        gd.to_f32(&arr, (GDExtensionVariantPtr)args[2]);
        do_put(c, n[0], n[1], &arr);
        gd.f32_free(&arr);
        break;
    case M_FETCH:
        for (i = 0; i < 5; i++)
            gd.to_int(&n[i], (GDExtensionVariantPtr)args[i]);
        gd.f32_new(&arr, NULL);
        do_fetch(c, n, &arr);
        gd.from_f32(ret, &arr);
        gd.f32_free(&arr);
        break;
    default:
        gd.to_int(&n[0], (GDExtensionVariantPtr)args[0]);
        gd.bytes_new(&arr, NULL);
        do_pcm(c, n[0], &arr);
        gd.from_bytes(ret, &arr);
        gd.bytes_free(&arr);
        break;
    }
}

static void core_ptrcall(void *which, GDExtensionClassInstancePtr p, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
{
    core_t *c = p;
    int64_t n[5];
    int i;
    switch ((int)(intptr_t)which) {
    case M_CMD:
        *(double *)ret = engine_cmd(c->e, (int)*(const int64_t *)args[0], *(const double *)args[1], *(const double *)args[2],
                                    *(const double *)args[3], *(const double *)args[4]);
        break;
    case M_PUT:
        do_put(c, *(const int64_t *)args[0], *(const int64_t *)args[1], args[2]);
        break;
    case M_FETCH:
        for (i = 0; i < 5; i++)
            n[i] = *(const int64_t *)args[i];
        f32_resize(ret, 0);
        do_fetch(c, n, ret);
        break;
    default:
        do_pcm(c, *(const int64_t *)args[0], ret);
        break;
    }
}

/* -------------------------------------------------------- SprocketPlayback */

typedef struct { int on; } play_t;

static GDExtensionObjectPtr play_create(void *userdata, GDExtensionBool notify)
{
    GDExtensionObjectPtr o = gd.construct(&n_resampled);
    play_t *p = calloc(1, sizeof *p);
    (void)userdata;
    (void)notify;
    gd.set_instance(o, &n_playback, p);
    return o;
}
static void play_free(void *userdata, GDExtensionClassInstancePtr p)
{
    (void)userdata;
    free(p);
}
#define VIRTUAL(name) static void name(GDExtensionClassInstancePtr inst, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret)
VIRTUAL(p_mix)
{
    float *out = *(float *const *)args[0];
    int64_t n = *(const int64_t *)args[1];
    if (current && ((play_t *)inst)->on)
        engine_pull(current, out, (int)n);
    else
        memset(out, 0, (size_t)n * 2 * sizeof(float));
    *(int64_t *)ret = n;
}
VIRTUAL(p_rate) { (void)inst; (void)args; *(double *)ret = SRATE; }
VIRTUAL(p_start) { (void)args; (void)ret; ((play_t *)inst)->on = 1; }
VIRTUAL(p_stop) { (void)args; (void)ret; ((play_t *)inst)->on = 0; }
VIRTUAL(p_playing) { (void)args; *(GDExtensionBool *)ret = (GDExtensionBool)((play_t *)inst)->on; }
VIRTUAL(p_loops) { (void)inst; (void)args; *(int64_t *)ret = 0; }
VIRTUAL(p_position) { (void)inst; (void)args; *(double *)ret = 0.0; }
VIRTUAL(p_seek) { (void)inst; (void)args; (void)ret; }

static GDExtensionClassCallVirtual play_virtual(void *userdata, GDExtensionConstStringNamePtr name, uint32_t hash)
{
    static const struct { name_t *n; GDExtensionClassCallVirtual f; } T[] = {
        {&v_mix, p_mix}, {&v_rate, p_rate}, {&v_start, p_start}, {&v_stop, p_stop},
        {&v_playing, p_playing}, {&v_loops, p_loops}, {&v_position, p_position}, {&v_seek, p_seek},
    };
    size_t i;
    (void)userdata;
    (void)hash;
    for (i = 0; i < sizeof T / sizeof T[0]; i++)
        if (memcmp(name, T[i].n, sizeof(void *)) == 0)   /* names are shared: same name, same pointer */
            return T[i].f;
    return NULL;
}

/* ------------------------------------------------------------ registration */

static void method(const char *text, int which, int argc, const GDExtensionVariantType *types, GDExtensionVariantType ret)
{
    GDExtensionPropertyInfo info[5], back;
    GDExtensionClassMethodArgumentMetadata meta[5], back_meta;
    GDExtensionClassMethodInfo m;
    name_t name, arg[5];
    static const char *LETTERS[5] = {"a", "b", "c", "d", "e"};
    int i;
    gd.name_new(&name, text, 0);
    memset(&m, 0, sizeof m);
    memset(&back, 0, sizeof back);
    for (i = 0; i < argc; i++) {
        gd.name_new(&arg[i], LETTERS[i], 0);
        memset(&info[i], 0, sizeof info[i]);
        info[i].type = types[i];
        info[i].name = &arg[i];
        info[i].class_name = &n_empty;
        info[i].hint_string = &s_empty;
        info[i].usage = 6;
        meta[i] = types[i] == GDEXTENSION_VARIANT_TYPE_INT ? GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64
                : types[i] == GDEXTENSION_VARIANT_TYPE_FLOAT ? GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE
                                                            : GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    }
    back.type = ret;
    back.name = &n_empty;
    back.class_name = &n_empty;
    back.hint_string = &s_empty;
    back.usage = 6;
    back_meta = ret == GDEXTENSION_VARIANT_TYPE_FLOAT ? GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE : GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    m.name = &name;
    m.method_userdata = (void *)(intptr_t)which;
    m.call_func = core_call;
    m.ptrcall_func = core_ptrcall;
    m.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
    m.has_return_value = ret != GDEXTENSION_VARIANT_TYPE_NIL;
    m.return_value_info = &back;
    m.return_value_metadata = back_meta;
    m.argument_count = (uint32_t)argc;
    m.arguments_info = info;
    m.arguments_metadata = meta;
    gd.register_method(library, &n_core, &m);
    for (i = 0; i < argc; i++)
        gd.name_free(&arg[i]);
    gd.name_free(&name);
}

static void on_start(void *userdata, GDExtensionInitializationLevel level)
{
    static const GDExtensionVariantType I = GDEXTENSION_VARIANT_TYPE_INT, F = GDEXTENSION_VARIANT_TYPE_FLOAT,
                                        A = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY;
    GDExtensionClassCreationInfo4 info;
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE)
        return;
    gd.name_new(&n_core, "SprocketCore", 0);
    gd.name_new(&n_refcounted, "RefCounted", 0);
    gd.name_new(&n_playback, "SprocketPlayback", 0);
    gd.name_new(&n_resampled, "AudioStreamPlaybackResampled", 0);
    gd.name_new(&n_empty, "", 0);
    gd.string_new(&s_empty, "");
    gd.name_new(&v_mix, "_mix_resampled", 0);
    gd.name_new(&v_rate, "_get_stream_sampling_rate", 0);
    gd.name_new(&v_start, "_start", 0);
    gd.name_new(&v_stop, "_stop", 0);
    gd.name_new(&v_playing, "_is_playing", 0);
    gd.name_new(&v_loops, "_get_loop_count", 0);
    gd.name_new(&v_position, "_get_playback_position", 0);
    gd.name_new(&v_seek, "_seek", 0);

    memset(&info, 0, sizeof info);
    info.is_exposed = 1;
    info.create_instance_func = core_create;
    info.free_instance_func = core_free;
    gd.register_class(library, &n_core, &n_refcounted, &info);
    {
        const GDExtensionVariantType cmd[5] = {I, F, F, F, F}, put[3] = {I, I, A}, fetch[5] = {I, I, I, I, I}, pcm[1] = {I};
        method("cmd", M_CMD, 5, cmd, F);
        method("put", M_PUT, 3, put, GDEXTENSION_VARIANT_TYPE_NIL);
        method("fetch", M_FETCH, 5, fetch, A);
        method("pcm", M_PCM, 1, pcm, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
    }
    memset(&info, 0, sizeof info);
    info.is_exposed = 1;
    info.create_instance_func = play_create;
    info.free_instance_func = play_free;
    info.get_virtual_func = play_virtual;
    gd.register_class(library, &n_playback, &n_resampled, &info);
}

static void on_end(void *userdata, GDExtensionInitializationLevel level)
{
    name_t *all[] = {&n_core, &n_refcounted, &n_playback, &n_resampled, &n_empty, &v_mix, &v_rate, &v_start,
                     &v_stop, &v_playing, &v_loops, &v_position, &v_seek};
    size_t i;
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE)
        return;
    gd.unregister_class(library, &n_playback);
    gd.unregister_class(library, &n_core);
    for (i = 0; i < sizeof all / sizeof all[0]; i++)
        gd.name_free(all[i]);
    gd.string_free(&s_empty);
}

GDExtensionBool __attribute__((visibility("default")))
sprocket_engine_init(GDExtensionInterfaceGetProcAddress get, GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init)
{
    GDExtensionInterfaceVariantGetPtrConstructor ctor = (GDExtensionInterfaceVariantGetPtrConstructor)get("variant_get_ptr_constructor");
    GDExtensionInterfaceVariantGetPtrDestructor dtor = (GDExtensionInterfaceVariantGetPtrDestructor)get("variant_get_ptr_destructor");
    GDExtensionInterfaceVariantGetPtrBuiltinMethod builtin = (GDExtensionInterfaceVariantGetPtrBuiltinMethod)get("variant_get_ptr_builtin_method");
    GDExtensionInterfaceGetVariantFromTypeConstructor from = (GDExtensionInterfaceGetVariantFromTypeConstructor)get("get_variant_from_type_constructor");
    GDExtensionInterfaceGetVariantToTypeConstructor to = (GDExtensionInterfaceGetVariantToTypeConstructor)get("get_variant_to_type_constructor");
    name_t size, resize;
    library = lib;
    gd.name_new = (GDExtensionInterfaceStringNameNewWithLatin1Chars)get("string_name_new_with_latin1_chars");
    gd.string_new = (GDExtensionInterfaceStringNewWithUtf8Chars)get("string_new_with_utf8_chars");
    gd.register_class = (GDExtensionInterfaceClassdbRegisterExtensionClass4)get("classdb_register_extension_class4");
    gd.register_method = (GDExtensionInterfaceClassdbRegisterExtensionClassMethod)get("classdb_register_extension_class_method");
    gd.unregister_class = (GDExtensionInterfaceClassdbUnregisterExtensionClass)get("classdb_unregister_extension_class");
    gd.construct = (GDExtensionInterfaceClassdbConstructObject)get("classdb_construct_object");
    gd.set_instance = (GDExtensionInterfaceObjectSetInstance)get("object_set_instance");
    gd.f32_at = (GDExtensionInterfacePackedFloat32ArrayOperatorIndex)get("packed_float32_array_operator_index");
    gd.f32_at_const = (GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst)get("packed_float32_array_operator_index_const");
    gd.byte_at = (GDExtensionInterfacePackedByteArrayOperatorIndex)get("packed_byte_array_operator_index");
    if (!ctor || !dtor || !builtin || !from || !to || !gd.name_new || !gd.string_new || !gd.register_class || !gd.register_method ||
        !gd.unregister_class || !gd.construct || !gd.set_instance || !gd.f32_at || !gd.f32_at_const || !gd.byte_at)
        return 0;                       /* a Godot too old for us: the app carries on with its original engine */
    gd.from_float = from(GDEXTENSION_VARIANT_TYPE_FLOAT);
    gd.from_f32 = from(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
    gd.from_bytes = from(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
    gd.to_int = to(GDEXTENSION_VARIANT_TYPE_INT);
    gd.to_float = to(GDEXTENSION_VARIANT_TYPE_FLOAT);
    gd.to_f32 = to(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
    gd.f32_new = ctor(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, 0);
    gd.bytes_new = ctor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);
    gd.f32_free = dtor(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
    gd.bytes_free = dtor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
    gd.name_free = dtor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    gd.string_free = dtor(GDEXTENSION_VARIANT_TYPE_STRING);
    gd.name_new(&size, "size", 0);
    gd.name_new(&resize, "resize", 0);
    gd.f32_size = builtin(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, &size, 3173160232);
    gd.f32_resize = builtin(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, &resize, 848867239);
    gd.bytes_resize = builtin(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &resize, 848867239);
    gd.name_free(&size);
    gd.name_free(&resize);
    if (!gd.f32_size || !gd.f32_resize || !gd.bytes_resize)
        return 0;
    init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    init->userdata = NULL;
    init->initialize = on_start;
    init->deinitialize = on_end;
    return 1;
}
