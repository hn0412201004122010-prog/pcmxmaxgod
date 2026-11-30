# PCMxMaxGod wire protocol — v1

Transport: plain TCP, iPhone connects **to** the PC. Default port `9911`.

Nothing here is encrypted. Both ends run on the same LAN and the stream is
a screen capture, not credentials — TLS would add latency and a certificate
problem for no gain. If this ever leaves the LAN, wrap it in a VPN.

## Framing

Every message is a 16-byte header followed by a payload.

```
offset  size  field
------  ----  ------------------------------------------------------------
0       1     magic       0xA7
1       1     type        see table below
2       2     flags       reserved, send 0
4       4     pts_ms      presentation timestamp, milliseconds, big-endian
8       4     length      payload length in bytes, big-endian, max 4 MiB
12      4     reserved    send 0
16      ...   payload
```

All integers are **big-endian**. `length` never exceeds 4 MiB; a receiver
that sees a larger value must drop the connection rather than allocate.

## Message types

| Value | Name | Direction | Payload |
|---|---|---|---|
| `0x01` | HELLO | iPhone → PC | UTF-8 JSON, see below |
| `0x02` | HELLO_ACK | PC → iPhone | UTF-8 JSON |
| `0x10` | VIDEO | iPhone → PC | one H.264 access unit, Annex-B (start codes `00 00 00 01`) |
| `0x11` | VIDEO_CONFIG | iPhone → PC | SPS + PPS, Annex-B concatenated |
| `0x20` | AUDIO | iPhone → PC | one AAC-LC frame, raw (no ADTS header) |
| `0x21` | AUDIO_CONFIG | iPhone → PC | 2-byte AudioSpecificConfig |
| `0x30` | TOUCH | PC → iPhone | UTF-8 JSON, see below |
| `0x40` | KEY | PC → iPhone | UTF-8 JSON, see below |
| `0xF0` | PING | either | empty |
| `0xF1` | PONG | either | empty |
| `0xFF` | BYE | either | UTF-8 reason |

## HELLO

Sent once, immediately after the TCP connection is established, before any
media. The PC answers with HELLO_ACK.

```json
{
  "v": 1,
  "device": "iPhone15,2",
  "name": "iPhone cua Olivia",
  "width": 1170,
  "height": 2532,
  "scale": 3.0,
  "orientation": "portrait",
  "codec": "h264",
  "fps": 60,
  "bitrate": 8000000,
  "audio": true,
  "touch": true
}
```

HELLO_ACK:

```json
{ "v": 1, "ok": true, "session": "<random hex>", "message": "ready" }
```

A rejected connection gets `{"v":1,"ok":false,"message":"<reason>"}` and the
PC closes the socket.

## VIDEO_CONFIG

Must arrive before the first VIDEO frame. Contains SPS then PPS with Annex-B
start codes:

```
00 00 00 01 <SPS NAL> 00 00 00 01 <PPS NAL>
```

The receiver builds its decoder from this. A second VIDEO_CONFIG mid-stream
is legal and means "rebuild the decoder" — the encoder emits one whenever
the resolution or orientation changes.

## VIDEO

One access unit per message. Annex-B framing. `pts_ms` is the capture
timestamp, monotonic, in milliseconds since the broadcast started.

Keyframes are marked by the H.264 NAL type itself (`nal_unit_type == 5`,
IDR); the `flags` field is not used for this.

## AUDIO / AUDIO_CONFIG

`AUDIO_CONFIG` carries the two-byte AudioSpecificConfig that
`AVAudioConverter` produces for AAC-LC. The receiver uses it to initialise
its decoder; every subsequent `AUDIO` message is one raw AAC frame.

Audio is optional. If the encoder cannot produce it, it sends
`{"audio": false}` in HELLO and no AUDIO messages at all.

## TOUCH

Sent from PC to iPhone, one per event. Coordinates are normalised 0.0–1.0
against the video frame, origin top-left, so the phone can rescale without
knowing the PC window size.

```json
{
  "phase": "down",
  "x": 0.4213,
  "y": 0.7381,
  "finger": 0
}
```

`phase` is one of `down`, `move`, `up`, `cancel`. `finger` is 0–4.

## KEY

```json
{ "key": "space", "phase": "down" }
```

`key` is a lowercase name (`space`, `escape`, `shift`, `a`…`z`, `0`…`9`).
`phase` is `down` or `up`. A receiver that does not implement hardware key
injection must ignore KEY messages rather than close the connection.

## Heartbeat

Either side may send PING at any time; the peer must answer PONG with the
same `pts_ms`. If no PONG arrives within 5 seconds, close the connection and
let the user reconnect. This catches a phone that went to sleep without
sending BYE.

## Connection lifecycle

```
iPhone                                PC
  |  TCP connect  ---->                |
  |  HELLO        ---->                |
  |               <----  HELLO_ACK     |
  |  VIDEO_CONFIG ---->                |
  |  AUDIO_CONFIG ---->                |
  |  VIDEO        ---->                |
  |  AUDIO        ---->                |
  |               <----  TOUCH/KEY     |
  |  PING         ---->                |
  |               <----  PONG          |
  |  BYE          ---->                |
```

## Why TCP and not UDP

UDP would shave latency, but it needs a jitter buffer, NACK/retransmit logic
and a congestion controller to be usable — that is a month of work and a
class of bug that is miserable to debug. On a clean 5 GHz LAN, TCP with
`socket.setNoDelay(true)` holds 60 fps at 1080p with a few tens of
milliseconds of latency, which is fine for mirroring. If it ever is not
enough, v2 can add a UDP mode alongside this one; the framing already
carries the sequence information a jitter buffer would need.

## Limits

- `length` cap: 4 MiB. Anything larger is a protocol error.
- One access unit per VIDEO message. Do not concatenate.
- The receiver must tolerate `pts_ms` going backwards after a reconnect.
- Maximum 5 fingers per TOUCH stream.
