// 背景に、人の形を薄く散らす。位置、大きさ、傾きは開くたびに変わる
(() => {
  const NS = "http://www.w3.org/2000/svg";
  const CELL = 92; // 1 人分のマス。この中でずらすので、偏りすぎず重なりにくい
  const seed = Math.random() * 1e6;
  // 同じマスには同じ値を返し、画面の幅や高さが変わっても、並びが入れ替わらないようにする
  const random = (col, row, n) => {
    const x = Math.sin(seed + col * 127.1 + row * 311.7 + n * 74.7) * 43758.5453;
    return x - Math.floor(x);
  };
  const svg = document.createElementNS(NS, "svg");
  svg.setAttribute("aria-hidden", "true");
  svg.style.cssText = "position:absolute;left:0;top:0;width:100%;z-index:-1;pointer-events:none;overflow:hidden";
  document.body.style.position = "relative";
  document.body.prepend(svg);

  const draw = () => {
    const width = document.body.clientWidth;
    const height = document.body.offsetHeight;
    svg.setAttribute("height", height);
    let people = "";
    for (let row = 0; row * CELL < height; row++) {
      for (let col = 0; col * CELL < width; col++) {
        const r = (n) => random(col, row, n);
        const x = (col + 0.5 + (r(1) - 0.5) * 0.8) * CELL;
        const y = (row + 0.5 + (r(2) - 0.5) * 0.8) * CELL;
        const scale = 0.6 + r(3) * 0.9;
        const angle = (r(4) - 0.5) * 30;
        people += `<g transform="translate(${x.toFixed(1)} ${y.toFixed(1)}) rotate(${angle.toFixed(1)}) scale(${scale.toFixed(2)})" fill-opacity="${(0.02 + r(5) * 0.075).toFixed(3)}"><circle cy="-13" r="8"/><path d="M-13 18V10a13 13 0 0 1 26 0v8z"/></g>`;
      }
    }
    svg.innerHTML = `<g fill="#2e705a">${people}</g>`;
  };
  new ResizeObserver(draw).observe(document.body);
})();
