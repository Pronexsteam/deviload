# Renders the voice DJ lines in scripts/dj-lines/lines.json with ElevenLabs into src/assets/dj/<lang>/<id>.mp3.
# The API key comes from the ELEVENLABS_API_KEY environment variable or a file given with --key-file; it is never
# printed or stored in the repository. Lines that already have a file are skipped, so a run can be resumed.
#   python scripts/generate-dj-voice.py --key-file <path> [--lang ru] [--only id1,id2] [--force]
import argparse, json, os, pathlib, sys, time, urllib.error, urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
LINES = ROOT / "scripts" / "dj-lines" / "lines.json"
OUT = ROOT / "src" / "assets" / "dj"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--key-file")
    parser.add_argument("--lang", action="append")
    parser.add_argument("--only")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--format", default="mp3_44100_64")
    args = parser.parse_args()
    key = os.environ.get("ELEVENLABS_API_KEY") or (pathlib.Path(args.key_file).read_text(encoding="utf-8").strip() if args.key_file else "")
    if not key:
        sys.exit("Set ELEVENLABS_API_KEY or pass --key-file")
    data = json.loads(LINES.read_text(encoding="utf-8"))
    langs = args.lang or list(data["voices"])
    only = set(args.only.split(",")) if args.only else None
    made = skipped = failed = 0
    for line in data["lines"]:
        if only and line["id"] not in only:
            continue
        for lang in langs:
            target = OUT / lang / f"{line['id']}.mp3"
            if target.exists() and not args.force:
                skipped += 1
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            body = json.dumps({"text": line[lang], "model_id": data["model"]}).encode()
            request = urllib.request.Request(
                f"https://api.elevenlabs.io/v1/text-to-speech/{data['voices'][lang]}?output_format={args.format}",
                data=body, headers={"xi-api-key": key, "content-type": "application/json", "accept": "audio/mpeg"})
            for attempt in range(3):
                try:
                    with urllib.request.urlopen(request, timeout=90) as response:
                        target.write_bytes(response.read())
                    made += 1
                    print(f"{lang}/{line['id']}  {target.stat().st_size // 1024} KB", flush=True)
                    break
                except urllib.error.HTTPError as error:
                    detail = error.read()[:200].decode("utf-8", "replace")
                    # A busy service asks to wait; anything else is reported and the line is left for the next run.
                    if error.code == 429 and attempt < 2:
                        time.sleep(10 * (attempt + 1))
                        continue
                    print(f"FAILED {lang}/{line['id']}: {error.code} {detail}", flush=True)
                    failed += 1
                    break
                except urllib.error.URLError as error:
                    if attempt < 2:
                        time.sleep(5)
                        continue
                    print(f"FAILED {lang}/{line['id']}: {error.reason}", flush=True)
                    failed += 1
    print(f"made {made}, skipped {skipped}, failed {failed}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
