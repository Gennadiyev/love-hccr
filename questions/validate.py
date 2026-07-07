#!/usr/bin/env python3
"""Validator for simplified-Chinese dictation question bank.

Checks all questions_*.json files in this directory:
  (a) valid JSON & schema/types
  (b) '?' count in `question` == number of chars in `answer`
  (c) no `answer` char appears in `definition` or any `hint`
  (d) no duplicate `answer` values globally
  (e) pinyin token count == answer char count; each token matches ^[a-zv]+[1-5]$
  (f) prints a summary (total count, violations with file/index)
"""
import glob
import json
import os
import re

DIR = os.path.dirname(os.path.abspath(__file__))
LABELS_PATH = os.path.join(DIR, "..", "model", "labels.txt")
PINYIN_RE = re.compile(r"^[a-zv]+[1-5]$")


def load_vocab():
    """Load the recognition model's vocabulary (GB2312 level-1, 3755 chars)."""
    try:
        with open(LABELS_PATH, encoding="utf-8") as f:
            text = f.read()
    except Exception as e:
        print(f"WARNING: could not load labels.txt: {e}")
        return None
    # single line of chars; drop any whitespace just in case
    return set(ch for ch in text if not ch.isspace())

REQUIRED_KEYS = {
    "question": str,
    "answer": str,
    "definition": str,
    "pinyin": str,
    "hint": list,
}


def main():
    files = sorted(glob.glob(os.path.join(DIR, "questions_*.json")))
    violations = []
    total = 0
    seen_answers = {}  # answer -> (file, index)
    vocab = load_vocab()

    for path in files:
        fname = os.path.basename(path)
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        except Exception as e:
            violations.append(f"{fname}: JSON load error: {e}")
            continue

        if not isinstance(data, list):
            violations.append(f"{fname}: top-level is not a list")
            continue
        if len(data) != 50:
            violations.append(f"{fname}: expected 50 items, got {len(data)}")

        for i, item in enumerate(data):
            loc = f"{fname}[{i}]"
            if not isinstance(item, dict):
                violations.append(f"{loc}: item is not an object")
                continue

            # schema/type check
            ok_schema = True
            for key, typ in REQUIRED_KEYS.items():
                if key not in item:
                    violations.append(f"{loc}: missing key '{key}'")
                    ok_schema = False
                elif not isinstance(item[key], typ):
                    violations.append(f"{loc}: key '{key}' wrong type")
                    ok_schema = False
            if not ok_schema:
                continue

            extra = set(item.keys()) - set(REQUIRED_KEYS.keys())
            if extra:
                violations.append(f"{loc}: unexpected keys {sorted(extra)}")

            question = item["question"]
            answer = item["answer"]
            definition = item["definition"]
            pinyin = item["pinyin"]
            hints = item["hint"]

            total += 1

            # hint entries must be strings; 0-3 of them
            if not all(isinstance(h, str) for h in hints):
                violations.append(f"{loc}: hint contains non-string")
            if len(hints) > 3:
                violations.append(f"{loc}: more than 3 hints")

            # (b) '?' count == answer char count
            qmarks = question.count("?")
            if qmarks != len(answer):
                violations.append(
                    f"{loc}: '?' count {qmarks} != answer len {len(answer)} "
                    f"(q={question!r} a={answer!r})"
                )

            # (c) no answer char in definition or hints
            ans_chars = set(answer)
            for ch in ans_chars:
                if ch in definition:
                    violations.append(
                        f"{loc}: answer char '{ch}' appears in definition"
                    )
            for hi, h in enumerate(hints):
                if isinstance(h, str):
                    for ch in ans_chars:
                        if ch in h:
                            violations.append(
                                f"{loc}: answer char '{ch}' appears in hint[{hi}]"
                            )

            # (d) duplicate answers
            if answer in seen_answers:
                violations.append(
                    f"{loc}: duplicate answer '{answer}' "
                    f"(first at {seen_answers[answer]})"
                )
            else:
                seen_answers[answer] = loc

            # (e) pinyin
            tokens = pinyin.split()
            if len(tokens) != len(answer):
                violations.append(
                    f"{loc}: pinyin token count {len(tokens)} != answer len "
                    f"{len(answer)} (pinyin={pinyin!r} a={answer!r})"
                )
            for tok in tokens:
                if not PINYIN_RE.match(tok):
                    violations.append(f"{loc}: bad pinyin token {tok!r}")

            # (g) every answer char must be in the model vocabulary
            if vocab is not None:
                oov = [ch for ch in answer if ch not in vocab]
                if oov:
                    violations.append(
                        f"{loc}: answer '{answer}' has out-of-vocab char(s) "
                        f"{oov} (not in labels.txt)"
                    )

    print("=" * 60)
    print(f"Files: {len(files)}")
    print(f"Total valid items counted: {total}")
    print(f"Unique answers: {len(seen_answers)}")
    print(f"Vocab loaded: {len(vocab) if vocab is not None else 'FAILED'}")
    print(f"Violations: {len(violations)}")
    print("=" * 60)
    for v in violations:
        print("  VIOLATION:", v)
    if not violations:
        print("ALL CHECKS PASSED")
    return 1 if violations else 0


if __name__ == "__main__":
    raise SystemExit(main())
