# Carousel Incident 3.0 — Gate 1 design cards

**Статус:** approved for implementation after the 2026-07-22 Carousel 2.0 rejection.  
**Обязательные решения:** `PC-DESIGN-001`, `PC-DESIGN-002`, `PC-DESIGN-003`.

## Flow / meaningful-choice card

1. **Видимое состояние.** Fault-tag на вращающейся платформе находится вне service fork; ремень провис,
   привод кашляет, beacon и конкретный конь дёргаются в ритм проскальзывания.
2. **Ближайшая цель.** Подвести fault-tag к вилке, поймать положение стопором и восстановить belt.
3. **Физические зоны.** Одна компактная machine bay содержит drive, plug, hatch, jog wheel, lock pin,
   tension ratchet и new-belt feed. Gate, restraint bank и маленький operator podium находятся у посадки.
4. **Решение.** Игрок выбирает scanner или шумную knock-диагностику, направление jog, момент lock и
   быстрый temporary ratchet либо надёжный replacement.
5. **Жизнеспособность вариантов.** Ratchet не требует spare, быстрее и ритмически сложнее, но оставляет
   риск будущего slip. New belt требует ресурс и дольше устанавливается, зато убирает риск.
6. **Последствия.** Alignment физически вращает ride; miss даёт один extra detent. Повтор ratchet-direction
   даёт slip/clang без потери уже освоенного шага. Belt choice остаётся видимым и persistent.
7. **Feedback.** Каждый input сразу двигает wheel/platform/pin/ratchet/belt. Звук, gauge и свидетели
   поддерживают геометрию; HUD только поясняет.
8. **Интенсивность.** Новичок использует scanner, reverse и reliable belt. Опытный игрок knock-тестит,
   ловит detent с первого раза и быстро держит ratchet rhythm.
9. **Solo/co-op.** Solo переключается между jog и pin в пределах одной рабочей зоны. В co-op один
   управляет jog, второй наблюдает tag и ловит pin; роли можно немедленно поменять.
10. **Ошибка/save/network.** Микроошибка восстанавливается ≤5 с и не уничтожает item. Host подтверждает
    detent, pin, strokes и commit; save хранит только committed progress.

## Fun / Juice card

1. **Fantasy.** «Мы вручную приручили старую карусель, поймали её на нужном зубце и заставили снова петь».
2. **Core pattern.** Смотреть на общий механизм, предсказывать инерцию/detent, координировать stop и
   поддерживать чередующийся ratchet rhythm.
3. **Choice.** Quiet scanner / loud knock; clockwise / reverse recovery; temporary ratchet / new belt;
   Family / Standard ride program.
4. **Fun mix.** People Fun и Fellowship — primary; Easy Fun — исследование механики; Hard Fun — короткий
   timing/rhythm; Serious Fun — восстановление живого парка; Sensation — движение и machinery sound.
5. **SDT.** Autonomy создают подходы и направление; competence — читаемое улучшение timing/rhythm;
   relatedness — общий объект, stop-call, pin assist и реакция свидетелей.
6. **Action feedback.** Anticipation: squeak/tag/wobble. Active: wheel kick, platform detent, pin bounce,
   ratchet arc, belt stretch. Commit: pin thunk, taut/new belt, motor catch. Rejection остаётся только для
   настоящих safety guards.
7. **World consequence.** Положение всей платформы, pin, belt и test motion меняются физически; temporary
   route влияет на будущий cycle.
8. **Social surface.** Товарищ видит направление jog, приближение tag, попытку pin, ratchet rhythm и может
   вовремя помочь или намеренно попросить ещё один безопасный detent.
9. **Failure/recovery.** Early pin bounces and advances one detent; repeated ratchet side slips and clangs.
   Оба эпизода понятны, немного нелепы и исправляются reverse/opposite stroke без reset.
10. **Variation.** Fault-tag start detent, queue pressure, spare availability, prior temporary repair,
    weather sound and player count alter the same core actions.
11. **Microdetails.** Один marked horse вздрагивает со squeak; guests track the moving tag; lock miss causes
    a brief group flinch; first motor catch gets cheer; repeated cues use restrained variants/cooldowns.
12. **Budget.** Один machinery cue per input, max one witness burst per miss, critical interlock cues win
    priority, distant guests receive no individual reaction nodes.
13. **Accessibility.** LMB/RMB rhythm can use remapped actions or toggle/alternating keys; tag uses shape
    plus color; no shake/flash required; captions duplicate critical sounds.
14. **Evidence.** Blind player discovers jog/reverse, explains a miss, uses three verbs in 30 seconds and
    describes the incident as handling a machine rather than completing a checklist.

## Research-to-mechanic trace

| Principle | Carousel implementation | Automated evidence | Human evidence |
|---|---|---|---|
| PEAK: useful friction creates social contact | jog and pin are adjacent complementary roles | distinct sockets can commit for different peers; solo remains valid | players spontaneously call “ещё/стоп” or point |
| R.E.P.O.: one shared unstable object | the whole rotating assembly moves under both players’ actions | authoritative detent replicated and persisted | both watch/talk about the same machine |
| Overcooked: roles change under interruption | either player can jog, lock, repair or fetch | no role/class ownership; claims are per socket | players swap jobs without instruction |
| Benign violation / causal slapstick | early pin gives one extra detent; bad ratchet side slips | bounded loss, no item loss, recovery ≤ next input | player explains cause and laughs rather than blames controls |
| Flow / SDT | direction, timing, diagnosis and repair path are chosen in-world | no suggested-next API; both branches valid | player reports control and growing skill |
| Fun/Juice | every input moves shared geometry and has aftermath | mute-state transforms and lifecycle tests | state readable without HUD; test launch feels like payoff |

## Prototype acceptance

- No service or operator wall containing a row of interchangeable hotspots.
- No mandatory operator-panel trip inside the repair procedure.
- Diagnosis can begin at the faulted machine.
- A player can jog forward and backward, miss and recover, and lock the correct detent.
- Temporary repair requires an alternating input rhythm rather than holding `E`.
- Reliable replacement remains a distinct resource path with visible belt installation.
- One hatch action moves both physical latches; safety semantics remain authoritative.
- Operation controls follow the boarding flow and are not mixed with repair controls.
- The first 30 seconds of repair expose scan/knock, jog/reverse and lock/ratchet verbs.
- Automated completion is necessary but not sufficient; Gate 1 remains open until human evidence passes.

