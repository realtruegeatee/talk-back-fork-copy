"""Plans the text-to-speech batches and cuts each recording into one file per line.

    python tools/voice_batches.py show SET          print the texts to synthesise
    python tools/voice_batches.py split MP3 SET N   cut batch N of SET
    python tools/voice_batches.py missing           list lines without a file

Lines in a batch are separated by <break time="2s"/>, so every pause of
MIN_GAP seconds or more is a cut. Files are named after the MD5 of the line,
which sound.gd recomputes at run time.
"""
import hashlib
import json
import pathlib
import subprocess
import sys

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "audio" / "voice"
RATE = 44100
MIN_GAP = 1.25
BATCH = 10
SEPARATOR = ' <break time="2s"/> '

NPC_EXTRA = ["I'm calling the police."]
OFFICER_EXTRA = ["That's enough. You're under arrest.", "All right. Keep the peace.",
                 "Stop moving and cooperate.", "You're under arrest.", "Fine issued. Stay out of trouble."]
NPC = ["punched", "attack", "close_insult", "stare", "bump", "insult_reply", "ambient", "shove",
       "bump_fast", "subdued", "no_defuse", "defuse_fail", "defuse_ok", "call_friends",
       "police_witness", "bystander_watch", "bystander_film", "bystander_cheer"]
def lines_for(voice):
    dialogue = json.loads((ROOT / "dialogue.json").read_text(encoding="utf-8"))
    if voice == "officer_m":
        lines = dialogue["police_warn"] + OFFICER_EXTRA
    elif voice == "m1":
        lines = [line for key in NPC for line in dialogue[key]] + NPC_EXTRA
    else:
        raise ValueError(f"Unknown voice set: {voice}")
    return list(dict.fromkeys(lines))


def batches(voice):
    lines = lines_for(voice)
    return [lines[i:i + BATCH] for i in range(0, len(lines), BATCH)]


def target(voice, line):
    return OUT / voice / (hashlib.md5(line.encode("utf-8")).hexdigest() + ".ogg")


def split(source, voice, number):
    lines = batches(voice)[number]
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", source, "-f", "f32le", "-ac", "1", "-ar", str(RATE), "-"],
                         capture_output=True, check=True).stdout
    audio = np.frombuffer(raw, dtype=np.float32)
    window = RATE // 100
    levels = np.sqrt(np.mean(audio[:len(audio) // window * window].reshape(-1, window) ** 2, axis=1))
    loud = np.flatnonzero(levels > max(levels.max() * 0.02, 0.002))
    cuts = np.flatnonzero(np.diff(loud) > MIN_GAP * 100)
    starts = [loud[0]] + [loud[i + 1] for i in cuts]
    ends = [loud[i] for i in cuts] + [loud[-1]]
    if len(starts) != len(lines):
        lengths = [round((e - s) / 100, 2) for s, e in zip(starts, ends)]
        sys.exit(f"Expected {len(lines)} lines, found {len(starts)} segments: {lengths}")
    (OUT / voice).mkdir(parents=True, exist_ok=True)
    for line, start, end in zip(lines, starts, ends):
        clip = audio[max(0, start * window - RATE // 25):(end + 1) * window + RATE // 8].copy()
        fade = min(len(clip), RATE // 50)
        clip[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
        clip *= min(3.0, 0.89 / max(np.abs(clip).max(), 1e-6))
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ac", "1", "-ar", str(RATE), "-i", "-",
                        "-c:a", "libvorbis", "-q:a", "3", str(target(voice, line))], input=clip.tobytes(), check=True)
        print(f"{(end - start) / 100:5.2f}s  {line}")


VOICES = ["m1", "officer_m"]

if __name__ == "__main__":
    if sys.argv[1] == "show":
        for index, lines in enumerate(batches(sys.argv[2])):
            print(f"--- {index}\n{SEPARATOR.join(lines)}")
    elif sys.argv[1] == "split":
        split(sys.argv[2], sys.argv[3], int(sys.argv[4]))
    else:
        missing = [(v, line) for v in VOICES for line in lines_for(v) if not target(v, line).exists()]
        print(len(missing), "missing")
        for voice, line in missing:
            print(voice, line)
