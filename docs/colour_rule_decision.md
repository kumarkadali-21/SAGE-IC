# Colour segmentation: candidate rules and recommendation

**Neither rule is a validated plant-disease detector.** Both flag pixels by colour only.

## The two candidates (implemented exactly as specified)

**Candidate A — yellow or brown** (`rule_sel = 0`)

```
yellow = R >= 150 && G >= 120 && B <= 130
brown  = R >= 70  && R > G && G > B && G <= 170
hit    = yellow || brown
```

**Candidate B — red-dominant** (`rule_sel = 1`, recommended)

```
hit = R > TR && R > G + DELTA_RG        TR = 120, DELTA_RG = 24
```
`G + DELTA_RG` is computed in 9 bits, so G = 255 cannot wrap to a small value.

All seven constants are Verilog parameters (`A_Y_R_MIN`, `A_Y_G_MIN`, `A_Y_B_MAX`,
`A_BR_R_MIN`, `A_BR_G_MAX`, `B_TR`, `B_DELTA_RG`) and match `verification/sage_model.py`.

## What each rule flags (typical field colours)

| Colour | RGB | Should flag | A | B |
|---|---|:-:|:-:|:-:|
| healthy leaf, shade | 50,100,40 | no | 0 | 0 |
| healthy leaf, typical | 70,130,50 | no | 0 | 0 |
| healthy leaf, **sunlit** | 150,200,90 | no | **1 (FP)** | 0 |
| young lime-green leaf | 170,210,70 | no | **1 (FP)** | 0 |
| chlorosis yellow | 210,200,80 | yes | 1 | **0 (FN)** |
| pale yellow | 230,220,140 | yes | 0 (FN) | 0 (FN) |
| necrotic brown | 120,80,40 | yes | 1 | **0 (FN)** |
| dark brown lesion | 80,55,35 | yes | 1 | **0 (FN)** |
| rust orange | 200,110,40 | yes | 1 | 1 |
| red/purple lesion | 170,60,70 | yes | 0 (FN) | 1 |
| dry soil | 150,120,90 | no | 1 (FP) | 1 (FP) |
| dark soil | 90,70,50 | no | 1 (FP) | 0 |
| red soil | 160,80,50 | no | 1 (FP) | 1 (FP) |
| sky / white | 230,235,245 | no | 0 | 0 |
| skin (hand in frame) | 220,170,140 | no | 1 (FP) | 1 (FP) |

Exhaustive check over the whole RGB cube (from `tb_colour_segmenter`): A flags 3,217,107
colours, B flags 5,667,840. Over the **green-dominant** part of the cube (G > R and G > B),
**A flags 13.1 % and B flags none**: B is mathematically incapable of flagging a pixel
whose green exceeds its red.

## Likely errors

* **A, false positives:** sunlit or young light-green leaves (the yellow branch only needs
  R ≥ 150, G ≥ 120, B ≤ 130), bare soil, straw, skin. **False negatives:** pale yellow
  with B > 130, purple/red lesions (G < B).
* **B, false positives:** reddish/brown soil, skin, red objects. **False negatives:**
  yellowing (R ≈ G), dark brown lesions (R ≤ 120), brown with R − G ≤ 24.

## Recommendation for the prototype: candidate B

For *selective* spraying the costliest error is spraying healthy crop. Healthy canopy is
most of every image, and in sunlight a large part of it falls in A's yellow window, so a
fully healthy zone can score HIGH under A. B never fires on green-dominant pixels at any
brightness and is robust to the laptop camera's auto-exposure.

Use B for demonstrations with **orange / rust / red-brown lesion** images. Switch to A
(`rule_sel = 0`) only for **yellowing** demos under controlled, dim lighting with dark-green
leaves. Both are on the chip; the pin is sampled at each frame start.

## Proposed next candidate (not implemented, needs data)

A *green-guarded* yellow/brown rule — candidate A plus `G <= R` (or `G <= R + k`) — keeps
A's coverage of yellowing and browning while rejecting every green-dominant pixel. It
should be calibrated on a labelled image set (e.g. PlantVillage) before being added as a
third `rule_sel` option.

## Directed tests

`verification/gen_seg_vectors.py` hits every threshold at T−1, T and T+1 with the other
terms held true, sweeps each channel 0…255 on four base colours, covers the `G + DELTA`
overflow region and adds 20,000 random colours (46,250 vectors, both rules). The bench
then sweeps all 16,777,216 colours for both rules against an independent reference.
