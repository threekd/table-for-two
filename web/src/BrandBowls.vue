<template>
  <svg viewBox="0 0 210 122" width="190" aria-label="两碗米饭" role="img">
    <ellipse cx="105" cy="110" rx="92" ry="9" fill="#f9dea0" />
    <path
      fill="#ff8979"
      stroke="#9c493d"
      stroke-width="3"
      d="M105 35 C68 7 98 1 105 17 C116 0 139 10 105 35Z"
    />
    <g
      v-for="(color, i) in ['#83a9bc', '#e89a94']"
      :key="i"
      :transform="'translate(' + (i * 96 + 9) + ' 0)'"
      stroke="#512e20"
      stroke-width="3.4"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <path
        d="M33 26q-6 -7 0 -13 M50 25q-6 -7 0 -14"
        stroke="#b37450"
        fill="none"
      />
      <path
        fill="#fffdf6"
        d="M5 61Q6 50 15 49Q18 37 30 40Q37 28 48 36Q60 28 67 41Q80 39 82 50Q93 50 91 61Z"
      />
      <path
        fill="#fff9ec"
        d="M5 61H91Q87 90 66 99V106Q48 112 30 106V99Q9 89 5 61Z"
      />
      <path d="M30 76q4-6 8 0m20 0q4-6 8 0M43 80q5 6 10 0" fill="none" />
      <path d="M21 80h5m44 0h5" stroke="#ffb59f" stroke-width="6" />
      <path d="M41 96l-4-4m11 4v-6m7 6 4-4" :stroke="color" stroke-width="4" />
    </g>
  </svg>
</template>
