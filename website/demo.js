/* Typing Land 宣传页 · 「打地鼠」试玩 + 页面小交互
   机制复刻应用内 WhackMolesScene：一只地鼠举着当前词，逐键打对后缩回洞里；
   连击升调音效思路复刻 SoundEngine（程序化合成，无音频文件）。 */
(function () {
  "use strict";

  // ?t=秒数 可缩短一局时长（回归测试用），默认 30 秒
  var DURATION = Math.min(30, parseInt(new URLSearchParams(location.search).get("t"), 10)) || 30;
  var PAIRS = ["fj", "jk", "dk", "kd", "sl", "ls", "a;", ";a", "fl", "js", "ka", "ds"];
  // 取自应用内课程词表 homeShort（Worlds.json / WordSets.json）
  var WORDS = ["add", "sad", "dad", "lad", "gas", "ask", "had", "lag", "fall", "hall",
               "flag", "glad", "glass", "half", "flask", "flash", "shall", "slash"];
  var KEYS = ["a", "s", "d", "f", "j", "k", "l", ";"];

  var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ---------- 页面小交互：徽章跑马灯复制 + 滚动浮现 ----------
  var track = document.getElementById("badge-track");
  if (track) track.innerHTML += track.innerHTML;

  var revealEls = document.querySelectorAll("[data-reveal]");
  if ("IntersectionObserver" in window && !reduceMotion) {
    // threshold 0：高个子元素（整块卡片高于视口）也能可靠触发
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) {
        if (en.isIntersecting) { en.target.classList.add("in"); io.unobserve(en.target); }
      });
    }, { threshold: 0, rootMargin: "0px 0px -36px 0px" });
    revealEls.forEach(function (el) { io.observe(el); });
  } else {
    revealEls.forEach(function (el) { el.classList.add("in"); });
  }

  // ---------- Demo ----------
  var holesEl = document.getElementById("demo-holes");
  if (!holesEl) return;

  var comboEl = document.getElementById("demo-combo");
  var comboNum = document.getElementById("demo-combo-num");
  var timerBar = document.getElementById("demo-timer-bar");
  var startOverlay = document.getElementById("demo-start");
  var doneOverlay = document.getElementById("demo-done");
  var startBtn = document.getElementById("demo-start-btn");
  var replayBtn = document.getElementById("demo-replay");
  var soundBtn = document.getElementById("demo-sound");
  var keysEl = document.getElementById("demo-keys");
  var cpmEl = document.getElementById("demo-cpm");
  var accEl = document.getElementById("demo-acc");
  var hitEl = document.getElementById("demo-hit");
  var starsWrap = doneOverlay.querySelector(".demo-stars");
  var starIcons = starsWrap.querySelectorAll(".demo-star");

  // 建洞与地鼠
  var holes = [];
  var moleTpl =
    '<div class="mole">' +
      '<div class="mole-bubble"></div>' +
      '<svg viewBox="0 0 120 100" aria-hidden="true">' +
        '<ellipse class="mole-body" cx="60" cy="56" rx="52" ry="42" fill="#9E7047" stroke="#734D29" stroke-width="3"/>' +
        '<ellipse cx="60" cy="66" rx="20" ry="13" fill="#E0A37F"/>' +
        '<circle cx="46" cy="44" r="4.5" fill="#1A1A1A"/>' +
        '<circle cx="74" cy="44" r="4.5" fill="#1A1A1A"/>' +
        '<g stroke="#FFF" stroke-width="2" stroke-linecap="round" opacity=".8">' +
          '<line x1="40" y1="66" x2="18" y2="62"/><line x1="40" y1="72" x2="18" y2="74"/>' +
          '<line x1="80" y1="66" x2="102" y2="62"/><line x1="80" y1="72" x2="102" y2="74"/>' +
        '</g>' +
      '</svg>' +
    '</div>';
  for (var i = 0; i < 6; i++) {
    var hole = document.createElement("div");
    hole.className = "demo-hole";
    hole.innerHTML = moleTpl;
    holesEl.appendChild(hole);
    holes.push({
      el: hole,
      mole: hole.querySelector(".mole"),
      bubble: hole.querySelector(".mole-bubble")
    });
  }
  // 地鼠身体按压动画需要 fill-box
  var style = document.createElement("style");
  style.textContent = ".mole-body{transform-box:fill-box;transform-origin:center bottom;transition:transform .12s}";
  document.head.appendChild(style);

  // 屏上按键
  var keycaps = {};
  KEYS.forEach(function (k) {
    var b = document.createElement("button");
    b.type = "button";
    b.className = "keycap";
    b.textContent = k === ";" ? ";" : k.toUpperCase();
    b.setAttribute("aria-label", k === ";" ? "分号键" : "字母 " + k.toUpperCase());
    b.addEventListener("click", function () { handleChar(k); });
    keysEl.appendChild(b);
    keycaps[k] = b;
  });

  // ---------- 音效（默认静音，记忆开关） ----------
  var audioCtx = null;
  var soundOn = false;
  try { soundOn = localStorage.getItem("tl-demo-sound") === "1"; } catch (e) {}
  function renderSound() {
    soundBtn.setAttribute("aria-pressed", soundOn ? "true" : "false");
    soundBtn.setAttribute("aria-label", soundOn ? "关闭音效" : "开启音效");
  }
  soundBtn.addEventListener("click", function () {
    soundOn = !soundOn;
    try { localStorage.setItem("tl-demo-sound", soundOn ? "1" : "0"); } catch (e) {}
    if (soundOn) ensureAudio();
    renderSound();
  });
  function ensureAudio() {
    if (!audioCtx) {
      var AC = window.AudioContext || window.webkitAudioContext;
      if (AC) audioCtx = new AC();
    }
    if (audioCtx && audioCtx.state === "suspended") audioCtx.resume();
  }
  function tone(freq, dur, type, gain) {
    if (!soundOn || !audioCtx) return;
    var t = audioCtx.currentTime;
    var o = audioCtx.createOscillator();
    var g = audioCtx.createGain();
    o.type = type || "square";
    o.frequency.value = freq;
    g.gain.setValueAtTime(gain || 0.06, t);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g).connect(audioCtx.destination);
    o.start(t); o.stop(t + dur);
  }
  // 连击升调：每 4 连击升一个全音，封顶后保持
  function comboFreq(combo) {
    var step = Math.min(Math.floor(combo / 4), 10);
    return 440 * Math.pow(2, step * 2 / 12);
  }

  // ---------- 游戏状态 ----------
  var state = "idle"; // idle | playing | done
  var units = [];
  var unitIndex = 0, charIndex = 0;
  var correct = 0, miss = 0, hits = 0, combo = 0;
  var activeHole = -1;
  var remaining = DURATION;
  var lastFrame = 0, rafId = 0;
  var nextTimer = 0;

  function shuffle(arr) {
    var a = arr.slice();
    for (var i = a.length - 1; i > 0; i--) {
      var j = Math.floor(Math.random() * (i + 1));
      var t = a[i]; a[i] = a[j]; a[j] = t;
    }
    return a;
  }
  // 前 4 个用地鼠字母对热身，其后词表与字母对交替
  function buildUnits() {
    var pairs = shuffle(PAIRS), words = shuffle(WORDS);
    var list = pairs.slice(0, 4);
    var wi = 0, pi = 4;
    while (list.length < 60) {
      list.push(words[wi++ % words.length]);
      list.push(pairs[pi++ % pairs.length]);
    }
    return list;
  }

  function setCombo(n) {
    combo = n;
    comboNum.textContent = n;
    if (!reduceMotion) {
      comboEl.classList.remove("hot");
      void comboEl.offsetWidth;
      comboEl.classList.add("hot");
    }
  }

  function popMole() {
    if (state !== "playing") return;
    var idx = Math.floor(Math.random() * 6);
    if (idx === activeHole) idx = (idx + 1 + Math.floor(Math.random() * 5)) % 6;
    if (activeHole >= 0) hideMole(holes[activeHole]);
    activeHole = idx;
    var unit = units[unitIndex];
    var h = holes[idx];
    h.bubble.textContent = unit;
    h.mole.classList.add("up");
    h.mole.classList.remove("hit", "shake");
    charIndex = 0;
  }
  function hideMole(h) {
    h.mole.classList.remove("up", "hit", "shake");
  }

  function handleChar(ch) {
    if (state !== "playing" || activeHole < 0) return;
    var h = holes[activeHole];
    var unit = units[unitIndex];
    var expected = unit.charAt(charIndex);
    var cap = keycaps[ch];
    if (ch === expected) {
      correct++;
      setCombo(combo + 1);
      tone(comboFreq(combo), 0.08, "square");
      if (cap) flashKey(cap, "lit-good");
      charIndex++;
      if (charIndex >= unit.length) {
        hits++;
        if (!reduceMotion) {
          h.mole.classList.add("hit");
          setTimeout(function () { hideMole(h); }, 110);
        } else {
          hideMole(h);
        }
        unitIndex++;
        setCombo(combo + 1); // 完整一词额外 +1，与应用 unitCompleted 一致
        clearTimeout(nextTimer);
        nextTimer = setTimeout(popMole, 260);
        if (unitIndex >= units.length) units = units.concat(buildUnits());
      }
    } else {
      miss++;
      setCombo(0);
      tone(130, 0.12, "sawtooth", 0.05);
      if (cap) flashKey(cap, "lit-bad");
      if (!reduceMotion) {
        h.mole.classList.remove("shake");
        void h.mole.offsetWidth;
        h.mole.classList.add("shake");
      }
    }
  }

  function flashKey(cap, cls) {
    cap.classList.add(cls);
    setTimeout(function () { cap.classList.remove(cls); }, 160);
  }

  // 主循环：rAF 计时。后台标签页浏览器会自动挂起 rAF；
  // 切回时的跳变由 visibilitychange 重置 lastFrame 吸收（窗口失焦不扣时间）
  function frame(ts) {
    if (state !== "playing") return;
    if (!lastFrame) lastFrame = ts;
    var dt = (ts - lastFrame) / 1000;
    lastFrame = ts;
    remaining -= dt;
    if (remaining <= 0) { remaining = 0; timerBar.style.width = "0%"; finish(); return; }
    timerBar.style.width = (remaining / DURATION * 100) + "%";
    rafId = requestAnimationFrame(frame);
  }

  function startGame() {
    ensureAudio();
    state = "playing";
    units = buildUnits();
    unitIndex = 0; charIndex = 0;
    correct = 0; miss = 0; hits = 0;
    remaining = DURATION; lastFrame = 0;
    setCombo(0);
    timerBar.style.width = "100%";
    startOverlay.classList.add("hidden");
    doneOverlay.classList.add("hidden");
    starsWrap.classList.remove("pop");
    starIcons.forEach(function (s) { s.classList.remove("lit"); });
    popMole();
    rafId = requestAnimationFrame(frame);
  }

  function finish() {
    state = "done";
    cancelAnimationFrame(rafId);
    clearTimeout(nextTimer);
    if (activeHole >= 0) { hideMole(holes[activeHole]); activeHole = -1; }
    var cpm = Math.round(correct / DURATION * 60);
    var total = correct + miss;
    var acc = total > 0 ? Math.round(correct / total * 100) : 100;
    var stars = (cpm >= 30 && acc >= 90) ? 3 : (cpm >= 15 ? 2 : 1);
    cpmEl.textContent = String(cpm);
    accEl.textContent = acc + "%";
    hitEl.textContent = String(hits);
    doneOverlay.classList.remove("hidden");
    tone(523, 0.12, "square"); setTimeout(function () { tone(659, 0.12, "square"); }, 130);
    setTimeout(function () { tone(784, 0.2, "square"); }, 260);
    // 星星逐颗点亮
    setTimeout(function () {
      starsWrap.classList.add("pop");
      for (var i = 0; i < stars; i++) { starIcons[i].classList.add("lit"); }
    }, reduceMotion ? 0 : 350);
    setTimeout(function () { replayBtn.focus({ preventScroll: true }); }, reduceMotion ? 0 : 900);
  }

  startBtn.addEventListener("click", startGame);
  replayBtn.addEventListener("click", startGame);

  document.addEventListener("keydown", function (e) {
    if (e.metaKey || e.ctrlKey || e.altKey || e.repeat) return;
    var ch = e.key.toLowerCase();
    if (ch === ";") { e.preventDefault(); handleChar(";"); return; }
    if (ch >= "a" && ch <= "z") handleChar(ch);
  });
  // 窗口失焦暂停由 document.hidden 判定覆盖；切回时重置帧基准防止时间跳变
  document.addEventListener("visibilitychange", function () {
    if (!document.hidden) lastFrame = 0;
  });

  renderSound();
})();
