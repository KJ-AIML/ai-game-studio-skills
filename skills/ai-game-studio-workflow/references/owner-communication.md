# Communicating with the owner

The owner is the art director and product owner, often not reading code. They judge by playing
the build and by looking at images next to their references. Optimise for their attention.

## Principles

- Reply in the owner's language. PolyDock: Thai sentences, English technical terms kept as-is
  (ENet, APK, ADR, FPS). Short sentences.
- Lead with a status table, then at most a few lines of context. No agent transcripts.
- Show, don't describe: side-by-side capture vs their concept for every visual claim.
- Numbers over adjectives ("ไม้ห่างลูก 0.15 m จากเดิม 1 m", not "much better").
- Ask only real decisions (taste, scope, priority, anything irreversible). Each question gets
  options and your recommendation; default to the recommendation if they don't answer and say so.
- Never report a pending agent's result. "ยังรันอยู่" is a valid status.
- Separate "verified on device" from "verified on desktop" from "read in code".

## Status table (Thai, typical mid-session update)

```markdown
| งาน | สถานะ | คะแนน reviewer | ต่อไป |
| --- | --- | --- | --- |
| ตัวละคร capybara (image-to-3D) | ✅ เสร็จ เล่นได้แล้ว | 8/10 | รอภาพ turnaround ตัวถัดไป |
| HUD 1:1 ตามคอนเซปต์ 2v2 | 🔄 รอบ 3 | 7/10 (รอบก่อน 6) | ย้ายเกจพิเศษกลับมุมตามภาพ |
| QA2 network | ⏳ ยังรันอยู่ | — | — |
| Perf บนแท็บเล็ต | ⏸ รอ adb (Wireless debugging ปิด) | — | ช่วยเปิด Wireless debugging ให้หน่อย |
```

## Asking a decision (Thai)

```markdown
**ต้องตัดสินใจ 1 ข้อ:** ผู้เล่นฝั่งไกลควบคุมแบบไหน
- A. Mirror: ขวาของผู้เล่น = ขวาของจอ (เด็กไม่ต้องคิดกลับด้าน) ← แนะนำ
- B. Puppet: ตัวละครทำตามมือจริง (ซ้าย/ขวากลับเมื่อมองจากจอ)
ถ้าไม่ตอบภายในรอบนี้ จะใช้ A ไปก่อน แล้วบันทึกเป็น ADR
```

(PolyDock: owner chose A → ADR 0009.)

## Release message (Thai)

```markdown
**Tennis Brothers v0.7.0 พร้อมเล่น** → `~/Downloads/PolyDock-TennisBrothers-v0.7.0.apk`
- ติดตั้งทับบนแท็บเล็ต + มือถือทุกเครื่อง (ต้องเป็นเวอร์ชันเดียวกัน)
- แก้: ไม้โดนลูกจริง, เท้าไม่ไถล, บอทพลาดได้, จอยต่อใหม่เองหลังจอดับ
- ยังเปิดอยู่: perf/ความร้อนบนแท็บเล็ตเล่นยาว (ต้องใช้ adb)
- ลองก่อน: 2v2 กับน้อง เสิร์ฟสลับฝั่ง ดูว่าคู่หูไม่ชนกัน
```

## Presenting a review round

1. One line: stream, round number, score, delta.
2. The side-by-side image(s).
3. The top 3 reviewer findings in plain words and what the builder will change.
4. Question only if a finding is a taste call (e.g. QA1-16 meter corners: "partially / by design,
   ให้เจ้าของตัดสิน").

## When the owner is unhappy

Strong negative feedback in PolyDock always traced to drift from their references (characters,
"blobby" primitives, AI-slop palette). Respond by: acknowledging the specific drift, re-reading the
references, stopping agents working on the drifted direction, saving the feedback as a memory note
about how to work, and showing the next round side by side. Do not defend the drift.
