#!/usr/bin/env python3
"""Generate minimal WAV fixtures with silence for caption golden tests."""
import struct
import sys

def write_wav(path, duration_seconds=5.0, sample_rate=16000):
    """Write a minimal WAV file with silence."""
    num_samples = int(duration_seconds * sample_rate)

    # WAV file structure
    channels = 1
    bytes_per_sample = 4  # 32-bit float
    byte_rate = sample_rate * channels * bytes_per_sample
    block_align = channels * bytes_per_sample

    # Subchunk1 (fmt)
    fmt_subchunk_size = 16
    audio_format = 3  # WAVE_FORMAT_IEEE_FLOAT

    # Subchunk2 (data)
    data_subchunk_size = num_samples * channels * bytes_per_sample

    # Total file size
    file_size = 36 + fmt_subchunk_size + data_subchunk_size

    with open(path, 'wb') as f:
        # RIFF header
        f.write(b'RIFF')
        f.write(struct.pack('<I', file_size))
        f.write(b'WAVE')

        # fmt subchunk
        f.write(b'fmt ')
        f.write(struct.pack('<I', fmt_subchunk_size))
        f.write(struct.pack('<HHIIHH', audio_format, channels, sample_rate,
                           byte_rate, block_align, 32))

        # data subchunk
        f.write(b'data')
        f.write(struct.pack('<I', data_subchunk_size))

        # Write silence (zeros) as 32-bit floats
        silence_sample = struct.pack('<f', 0.0)
        for _ in range(num_samples):
            f.write(silence_sample)

if __name__ == '__main__':
    output_dir = 'fixtures/golden/captions/audio'

    # Generate Hebrew speech fixture (silence for now - will be recorded with real speech)
    write_wav(f'{output_dir}/zipformer-he-speech.wav', duration_seconds=5.0)
    print(f"Generated {output_dir}/zipformer-he-speech.wav")

    # Generate English speech fixture (silence for now - will be recorded with real speech)
    write_wav(f'{output_dir}/parakeet-en-speech.wav', duration_seconds=5.0)
    print(f"Generated {output_dir}/parakeet-en-speech.wav")
