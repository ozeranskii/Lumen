// The light on Lumen's website: an orb that turns on and off, with the app's brightness
// and color temperature sliders and its scenes. Its color lights the page through the
// --glow, --level and --power custom properties. Without this script, the page shows the
// light on and leaves the controls hidden.

const demo = document.querySelector("[data-demo]");

if (demo) {
  const root = document.documentElement;
  const power = demo.querySelector("[data-power]");
  const brightness = demo.querySelector("#brightness");
  const temperature = demo.querySelector("#temperature");
  const brightnessOutput = demo.querySelector('[data-output="brightness"]');
  const temperatureOutput = demo.querySelector('[data-output="temperature"]');
  const scenes = [...demo.querySelectorAll("[data-scene]")];
  const number = new Intl.NumberFormat("en-US");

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
      ? `color-mix(in oklch, var(--glow-neutral) ${(t * 200).toFixed(1)}%, var(--glow-warm))`
      : `color-mix(in oklch, var(--glow-cool) ${((t - 0.5) * 200).toFixed(1)}%, var(--glow-neutral))`;
  };

  const render = () => {
    const glow = light.color
      ? `hsl(${light.color.hue} ${light.color.saturation}% 62%)`
      : whiteGlow(light.kelvin);
    root.style.setProperty("--glow", glow);
    root.style.setProperty("--level", (light.level / 100).toFixed(2));
    root.style.setProperty("--power", light.on ? "1" : "0");

    power.setAttribute("aria-pressed", String(light.on));
    brightness.value = light.level;
    brightness.style.setProperty("--fill", `${((light.level - 1) / 99) * 100}%`);
    brightness.setAttribute("aria-valuetext", `${light.level}%`);
    brightnessOutput.value = `${light.level}%`;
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

  power.addEventListener("click", () => {
    light.on = !light.on;
    render();
  });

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

  demo.querySelector("[data-controls]").hidden = false;
  render();
}
