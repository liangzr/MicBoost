// C wrapper around the WebRTC AEC3 echo canceller. 48 kHz mono, 480-sample frames.
#ifdef __cplusplus
extern "C" {
#endif
typedef struct EchoCanceller EchoCanceller;
EchoCanceller *echo_create(void);
void echo_destroy(EchoCanceller *e);
/// Forgets the learned speaker delay and room.
void echo_reset(EchoCanceller *e);
/// `playback` is what the computer is playing; `mic` is cleaned in place.
void echo_process(EchoCanceller *e, const float *playback, float *mic);
#ifdef __cplusplus
}
#endif
