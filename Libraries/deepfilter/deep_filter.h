// Subset of the DeepFilterNet C API (libDF/src/capi.rs) used by MicBoost.
#include <stddef.h>
typedef struct DFState DFState;
DFState *df_create(const char *path, float atten_lim, const char *log_level);
size_t df_get_frame_length(DFState *st);
void df_set_post_filter_beta(DFState *st, float beta);
float df_process_frame(DFState *st, float *input, float *output);
void df_free(DFState *st);
