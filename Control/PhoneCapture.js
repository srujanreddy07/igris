// Collect 42–46 ms at a time on the audio thread. The page decides when a
// complete utterance is ready. No audio is played back through this node.
class IgrisInput extends AudioWorkletProcessor {
  constructor() {
    super();
    this.frame = new Float32Array(2048);
    this.position = 0;
    this.enabled = false;
    this.version = 0;
    this.port.onmessage = event => {
      this.enabled = event.data.active;
      this.version = event.data.version;
      this.position = 0;
      this.frame.fill(0);
    };
  }
  process(inputs) {
    const channel = inputs[0]?.[0];
    if (this.enabled && channel) {
      for (const sample of channel) {
        this.frame[this.position++] = sample;
        if (this.position === this.frame.length) {
          this.port.postMessage({ version: this.version, frame: this.frame }, [this.frame.buffer]);
          this.frame = new Float32Array(2048);
          this.position = 0;
        }
      }
    }
    return true;
  }
}
registerProcessor("igris-input", IgrisInput);
