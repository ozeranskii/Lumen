// Lumen's website: the masthead, the light to try and the room it lights, the overview's
// recording, and the features' stage.
//
// The light is the bulb of Lumen's icon. It turns on and off, with the app's brightness and
// color temperature sliders and its scenes, and its color lights the page through the
// --glow, --level and --power custom properties. Without this script, the page shows the
// light on, leaves its controls hidden, and lists the features one after another.

const root = document.documentElement;
root.classList.add("js");

// The masthead turns to glass once the page scrolls, and offers the download once the
// hero's own button is out of sight.
const masthead = document.querySelector(".masthead");
const heroDownload = document.querySelector("[data-download]");

if (masthead) {
  const markScrolled = () => masthead.classList.toggle("is-scrolled", scrollY > 8);
  addEventListener("scroll", markScrolled, { passive: true });
  markScrolled();
}

if (masthead && heroDownload) {
  new IntersectionObserver(([entry]) => {
    const above = entry.boundingClientRect.bottom < 0;
    masthead.classList.toggle("is-past-download", !entry.isIntersecting && above);
  }).observe(heroDownload);
}

const demo = document.querySelector("[data-demo]");

if (demo) {
  // The light's switch and scenes: the demo's own, and the room's, which show the same light.
  const powers = [...document.querySelectorAll("[data-power]")];
  const brightness = demo.querySelector("#brightness");
  const temperature = demo.querySelector("#temperature");
  const brightnessOutput = demo.querySelector('[data-output="brightness"]');
  const temperatureOutput = demo.querySelector('[data-output="temperature"]');
  const scenes = [...document.querySelectorAll("[data-scene]")];
  // Numbers follow the page's language: 2,700 K and 40% in English, 2 700 K and 40 % in Russian.
  const number = new Intl.NumberFormat(root.lang);
  const percent = new Intl.NumberFormat(root.lang, { style: "percent" });

  // The state of the light. A color scene sets a hue and saturation; moving the color
  // temperature slider goes back to white light, as in the app.
  const light = { on: true, level: 40, kelvin: 2700, color: null };

  // Where a white light's color lies between warm (0) and cool (1), measured in mireds,
  // the unit Matter lights use, so equal steps look like equal changes.
  const coolness = (kelvin) => {
    const warmest = 1e6 / Number(temperature.min);
    const coolest = 1e6 / Number(temperature.max);
    return (warmest - 1e6 / kelvin) / (warmest - coolest);
  };

  // The app's glow for white light: warm through neutral to cool.
  const whiteGlow = (kelvin) => {
    const t = coolness(kelvin);
    return t <= 0.5
      ? `color-mix(in oklab, var(--glow-neutral) ${(t * 200).toFixed(1)}%, var(--glow-warm))`
      : `color-mix(in oklab, var(--glow-cool) ${((t - 0.5) * 200).toFixed(1)}%, var(--glow-neutral))`;
  };

  const render = () => {
    const glow = light.color
      ? `hsl(${light.color.hue} ${light.color.saturation}% 62%)`
      : whiteGlow(light.kelvin);
    root.style.setProperty("--glow", glow);
    root.style.setProperty("--level", (light.level / 100).toFixed(2));
    root.style.setProperty("--power", light.on ? "1" : "0");

    for (const power of powers) power.setAttribute("aria-pressed", String(light.on));
    brightness.value = light.level;
    brightness.style.setProperty("--fill", `${((light.level - 1) / 99) * 100}%`);
    const levelText = percent.format(light.level / 100);
    brightness.setAttribute("aria-valuetext", levelText);
    brightnessOutput.value = levelText;
    temperature.value = light.kelvin;
    const kelvinText = `${number.format(light.kelvin)} K`;
    temperature.setAttribute("aria-valuetext", kelvinText);
    temperatureOutput.value = kelvinText;

    for (const button of scenes) {
      const [kelvin, level, hue] = button.dataset.scene.split(" ").map(Number);
      const matches =
        light.on &&
        light.level === level &&
        (hue === undefined
          ? light.color === null && light.kelvin === kelvin
          : light.color !== null && light.color.hue === hue);
      button.setAttribute("aria-pressed", String(matches));
    }
  };

  for (const power of powers) {
    power.addEventListener("click", () => {
      light.on = !light.on;
      render();
    });
  }

  brightness.addEventListener("input", () => {
    light.level = Number(brightness.value);
    light.on = true;
    render();
  });

  temperature.addEventListener("input", () => {
    light.kelvin = Number(temperature.value);
    light.color = null;
    light.on = true;
    render();
  });

  for (const button of scenes) {
    button.addEventListener("click", () => {
      const [kelvin, level, hue, saturation] = button.dataset.scene.split(" ").map(Number);
      Object.assign(light, {
        on: true,
        level,
        kelvin,
        color: hue === undefined ? null : { hue, saturation },
      });
      render();
    });
  }

  for (const controls of document.querySelectorAll("[data-controls], [data-room-controls]")) {
    controls.hidden = false;
  }
  render();
}

// The features' stage: the step whose text is in the middle of the window shows its
// screenshot, and the room takes the color of the light in it.
const story = document.querySelector("[data-story]");

if (story && "IntersectionObserver" in window) {
  const steps = [...story.querySelectorAll(".step")];
  let active = null;

  const activate = (step) => {
    active = step;
    for (const each of steps) each.classList.toggle("is-active", each === step);
    root.style.setProperty("--tint", `var(--tint-${step.dataset.tint})`);
  };

  const reading = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) activate(entry.target.closest(".step"));
      }
    },
    { rootMargin: "-45% 0px -45% 0px" },
  );
  for (const step of steps) reading.observe(step.querySelector(".step__copy"));

  // The room's light goes out when the features leave the window.
  const presence = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) root.style.setProperty("--tint", "transparent");
    else if (active) activate(active);
  });
  presence.observe(story);

  activate(steps[0]);
}

// The overview's recording plays while it's on screen, unless the person prefers less
// motion or pauses it; its button stops it at any time.
const tour = document.querySelector("[data-tour]");

if (tour) {
  const video = tour.querySelector("video");
  const toggle = tour.querySelector("button");
  const labels = JSON.parse(toggle.dataset.labels ?? '{"pause":"Pause","play":"Play"}');
  let stopped = matchMedia("(prefers-reduced-motion: reduce)").matches;
  let visible = false;

  const update = () => {
    if (visible && !stopped) {
      video.play().catch(() => {});
    } else {
      video.pause();
    }
    toggle.textContent = stopped ? labels.play : labels.pause;
  };

  toggle.addEventListener("click", () => {
    stopped = !stopped;
    update();
  });
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    update();
  }).observe(video);
  toggle.hidden = false;
}
