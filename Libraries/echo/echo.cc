#include "echo.h"

#include "api/audio/audio_processing.h"
#include "modules/audio_processing/aec3/echo_canceller3.h"

struct EchoCanceller {
  rtc::scoped_refptr<webrtc::AudioProcessing> apm;
};

// Bluetooth speakers can lag by more than the 500 ms that AEC3 searches by default,
// and then no echo is removed at all. Search twice as far.
struct LongDelayFactory : webrtc::EchoControlFactory {
  std::unique_ptr<webrtc::EchoControl> Create(int rate, int render, int capture) override {
    webrtc::EchoCanceller3Config c;
    c.delay.num_filters = 10;
    return std::make_unique<webrtc::EchoCanceller3>(c, std::nullopt, rate, render, capture);
  }
};

void echo_reset(EchoCanceller *e) {
  e->apm = webrtc::AudioProcessingBuilder()
               .SetEchoControlFactory(std::make_unique<LongDelayFactory>())
               .Create();
  webrtc::AudioProcessing::Config c;
  c.echo_canceller.enabled = true;
  c.echo_canceller.mobile_mode = false;
  c.high_pass_filter.enabled = true;
  // Noise reduction and gain stay in MicBoost's own stages.
  c.noise_suppression.enabled = false;
  c.gain_controller1.enabled = false;
  c.gain_controller2.enabled = false;
  e->apm->ApplyConfig(c);
}

EchoCanceller *echo_create(void) {
  auto *e = new EchoCanceller;
  echo_reset(e);
  return e;
}

void echo_destroy(EchoCanceller *e) { delete e; }

void echo_process(EchoCanceller *e, const float *playback, float *mic) {
  const webrtc::StreamConfig mono(48000, 1);
  float unused[480];
  float *out = unused;
  e->apm->ProcessReverseStream(&playback, mono, mono, &out);
  e->apm->set_stream_delay_ms(0);  // AEC3 estimates the real delay itself
  e->apm->ProcessStream(&mic, mono, mono, &mic);
}
