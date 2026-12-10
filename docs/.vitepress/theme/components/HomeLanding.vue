<script setup>
import { computed, onMounted, onUnmounted, ref } from "vue";
import { landingCodeHtml } from "./landingCode";

const current = ref(0);
const playing = ref(true);
const run = ref(1);
let timer;

const steps = [
  {
    lane: "call",
    label: "Call enters",
    title: "1 · cassandra.zig accepts the call",
    detail: "A Cassandra CQL v4 driver for Zig 0.17.",
    flags: "no result yet",
    trace: "call → cassandra",
  },
  {
    lane: "call",
    label: "Module takes over",
    title: "2 · cassandra takes over",
    detail: "The module owns the work and returns a typed result to the caller.",
    flags: "working",
    trace: "cassandra → handle",
  },
  {
    lane: "call",
    label: "State is checked",
    title: "3 · State is checked",
    detail: "The current state decides whether the call proceeds or returns early.",
    flags: "ready",
    trace: "check → proceed",
  },
  {
    lane: "call",
    label: "Work runs",
    title: "4 · The work runs",
    detail: "The function does its work and records the outcome for the next step.",
    flags: "done ✓",
    trace: "work → result",
  },
  {
    lane: "result",
    label: "Result is recorded",
    title: "5 · The result is recorded",
    detail: "The outcome is captured so later steps can inspect it.",
    flags: "recorded ✓",
    trace: "result → record",
  },
  {
    lane: "result",
    label: "Decision is made",
    title: "6 · A decision is made",
    detail: "The module decides what to do with the outcome: continue or stop.",
    flags: "continue",
    trace: "decide → continue",
  },
  {
    lane: "result",
    label: "Work completes",
    title: "7 · The work completes",
    detail: "A Cassandra CQL v4 driver for Zig 0.17.",
    flags: "done ✓ ok ✓",
    trace: "work → Ok",
  },
  {
    lane: "result",
    label: "Value is returned",
    title: "8 · cassandra.zig returns the value",
    detail: "The caller receives the final, typed value from the module.",
    flags: "Outcome.ok",
    trace: "cassandra → Ok",
  },
];

const trace = computed(() => steps.slice(0, current.value + 1).map((s) => s.trace));
const active = computed(() => steps[current.value]);

function select(index) {
  current.value = index;
  playing.value = false;
  clearInterval(timer);
}

function advance() {
  if (current.value < steps.length - 1) {
    current.value += 1;
  } else {
    current.value = 0;
    run.value += 1;
  }
}

onMounted(() => {
  timer = setInterval(advance, 1400);
});

onUnmounted(() => clearInterval(timer));
</script>

<template>
  <div class="fs-home">
    <section class="hero container">
      <div class="hero-grid">
        <div class="hero-copy">
          <div class="eyebrow">A Cassandra CQL v4 driver for Zig 0.17.</div>
          <h1>cassandra.zig<br /><span class="hl">A Cassandra CQL v4 driver for Zig 0.17.</span></h1>
          <p class="lead">
            A Cassandra CQL v4 driver for Zig 0.17.
          </p>
          <div class="cta">
            <a class="btn btn-accent" href="/start">Get started <span>→</span></a>
            <a class="btn" href="/guide">Read the guide</a>
          </div>
          <div class="band">
            <span class="band-tag">VERIFIED</span>
            <span><code>zig build test</code> · Debug + ReleaseSafe</span>
          </div>
        </div>

        <div class="hero-term">
          <div class="note">one logical call</div>
          <div class="term">
            <div class="term-bar">
              <span class="dot r"></span><span class="dot y"></span><span class="dot g"></span>
              <span class="term-title">call trace · run {{ run }}</span>
              <span class="term-status" :class="{ live: playing, paused: !playing }">
                {{ playing ? 'auto' : 'manual' }}
              </span>
            </div>
            <pre class="term-body"><span v-for="(line, i) in trace" :key="`${run}-${i}`" class="line"><span class="p">{{ '› ' }}</span>{{ line }}</span><span class="cursor">▋</span></pre>
          </div>
        </div>
      </div>
    </section>
  </div>
</template>
