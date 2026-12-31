const dataOf = (toy) => JSON.parse(document.querySelector(`script[data-toy="${toy}"]`).textContent);

function finder(id) {
  const root = document.getElementById(id);
  return { root, find: (name) => root.querySelector(`[data-${name}]`) };
}

const SHAPES = {
  circle: ['<circle cx="110" cy="90" r="64"/>', 'M64 78A50 50 0 0 1 112 40'],
  rectangle: [
    '<rect x="26" y="38" width="168" height="104" rx="9"/>',
    'M40 74V60Q40 52 48 52H112',
  ],
  triangle: [
    '<path d="M110 26Q116 26 120 33L186 143Q191 154 179 154H41Q29 154 34 143L100 33Q104 26 110 26Z"/>',
    'M64 112L102 49',
  ],
  drop: ['<path d="M110 22C126 54 160 82 160 110A50 50 0 0 1 60 110C60 82 94 54 110 22Z"/>', 'M76 112Q78 92 94 74'],
};

let stones = 0;

function stone(shape, className = '') {
  const [outline, shine] = SHAPES[shape];
  const id = `stone-${stones++}`;

  return `<g class="stone ${className}">
    <defs>
      <linearGradient id="${id}-fill" x1="0" y1="0" x2=".7" y2="1">
        <stop offset="0" class="stone-light"/>
        <stop offset=".45" class="stone-mid"/>
        <stop offset="1" class="stone-deep"/>
      </linearGradient>
      <clipPath id="${id}-clip">${outline}</clipPath>
    </defs>
    <g fill="#030806" opacity=".55" transform="translate(5 10)">${outline}</g>
    <g fill="url(#${id}-fill)">${outline}</g>
    <g clip-path="url(#${id}-clip)" fill="none" stroke-linecap="round">
      <path d="M10 128Q70 82 122 116T220 78" stroke="#fff" stroke-opacity=".17" stroke-width="13"/>
      <path d="M0 158Q80 126 142 146T230 118" stroke="#000" stroke-opacity=".18" stroke-width="9"/>
      <g stroke="#fff" stroke-opacity=".4" stroke-width="3">${outline}</g>
      <path d="${shine}" stroke="#fff" stroke-opacity=".75" stroke-width="6"/>
    </g>
  </g>`;
}

const slot = (shape) => `<g class="slot">${SHAPES[shape][0]}</g>`;

const picture = (inner) => `<svg viewBox="0 0 220 176" aria-hidden="true">${inner}</svg>`;

function describe({ state, value, error, message }) {
  return {
    marked: '# => a Task. Nothing has run.',
    raised: `# raises ${error}:\n#   ${message}`,
  }[state] ?? `# => ${value}`;
}

function commentLine(text, raised) {
  const line = document.createElement('span');
  line.className = raised ? 't-err' : 't-out';
  line.textContent = text;
  return line.outerHTML;
}

function mountWall() {
  const { root, find } = finder('wall');
  const files = [...root.querySelectorAll('button')];

  function draw() {
    const count = files.filter((file) => file.getAttribute('aria-pressed') === 'true').length;
    find('count').textContent = count === 0
      ? 'All Ruby. Touch a file to start.'
      : `${count} of ${files.length} files ${count === 1 ? 'is' : 'are'} Jade.`
        + (count === files.length ? '' : ' The rest of the app didn’t change.');
  }

  root.addEventListener('click', (event) => {
    const file = event.target.closest('button');
    if (!file) return;
    const jade = file.getAttribute('aria-pressed') !== 'true';
    file.setAttribute('aria-pressed', jade);
    file.textContent = file.textContent.trim().replace(/\.\w+$/, jade ? '.jd' : '.rb');
    draw();
  });

  draw();
}

const BLANK_SHAPE = { Disc: 'circle', Slab: 'rectangle', Wedge: 'triangle' };

function mountCases({ code, error }) {
  const { root, find } = finder('cases');
  const { source, branches, results } = dataOf('cases');
  const variants = Object.keys(branches);
  let missing = [variants.at(-1)];

  find('stones').innerHTML = variants
    .map((name) => {
      const shape = BLANK_SHAPE[name];
      return `<button type="button" data-variant="${name}">
        ${picture(slot(shape) + stone(shape))}<span>${name}</span><small></small></button>`;
    })
    .join('');

  find('source').innerHTML = source.trimEnd().split('\n')
    .map((line) => {
      const name = variants.find((variant) => branches[variant].trimEnd() === line);
      return name
        ? `<button type="button" class="line" data-variant="${name}">${code(line)}</button>`
        : `<span class="line">${code(line)}</span>`;
    })
    .join('');

  function draw() {
    const compiles = missing.length === 0;
    const last = missing.length === variants.length - 1;

    root.querySelectorAll('[data-variant]').forEach((button) => {
      const handled = !missing.includes(button.dataset.variant);
      button.classList.toggle('off', !handled);
      button.setAttribute('aria-pressed', handled);
      button.setAttribute('aria-disabled', handled && last);
    });

    find('stones').querySelectorAll('small').forEach((label, i) => {
      const handled = !missing.includes(variants[i]);
      label.textContent = !handled ? 'missing' : last ? 'handled, keep one' : 'handled';
    });

    root.classList.toggle('bad', !compiles);
    find('file').textContent = compiles ? 'blanks.rb' : 'jade check blanks.jd';
    find('verdict').textContent = compiles ? 'compiles' : `error, ${missing.join(' and ')} missing`;
    find('output').innerHTML = (compiles ? code : error)(results[missing.join(',')]);
  }

  root.addEventListener('click', (event) => {
    const button = event.target.closest('[data-variant]');
    if (!button || button.getAttribute('aria-disabled') === 'true') return;
    const name = button.dataset.variant;
    missing = variants.filter((variant) => missing.includes(variant) !== (variant === name));
    draw();
  });

  draw();
}

const TAG_TYPE = { name: 'String', grams: 'Int', origin: 'String' };
const NEXT = { right: 'wrong', wrong: 'missing', missing: 'right' };

const TAG_STATUS = {
  right: (type) => type,
  wrong: (type) => `needs ${type}`,
  missing: () => 'missing',
};

const paperTag = () => `<g class="tag">
  <path class="paper" d="M52 46H168Q176 46 176 54V136Q176 144 168 144H52Q44 144 44 136V54Q44 46 52 46Z"/>
  <text x="110" y="112"></text></g>
  <path class="stub" d="M52 46H168Q176 46 176 54V72L160 64L146 76L128 65L112 77L94 66L78 76L60 65L44 74V54Q44 46 52 46Z"/>
  <path class="string" d="M110 60C104 40 118 22 110 0"/><circle class="eyelet" cx="110" cy="60" r="6"/>`;

const roughStone = () => `<g class="rough">
  <path fill="#030806" opacity=".55" d="M45 118L57 60L103 34L163 50L189 102L161 156L83 162Z"/>
  <path fill="#5C7568" d="M40 108L52 50L98 24L158 40L184 92L156 146L78 152Z"/>
  <path fill="#7F9A8B" d="M52 50L98 24L158 40L112 66Z"/>
  <path fill="#425A4E" d="M112 66L158 40L184 92L156 146L104 108Z"/>
  <path fill="#334A3F" d="M104 108L156 146L78 152Z"/>
</g>`;

const carvedDisc = () => `<g class="carved">${stone('circle')}
  <circle class="hole" cx="110" cy="90" r="20"/></g>`;

function mountEdge({ code }) {
  const { root, find } = finder('edge');
  const { source, tags, results } = dataOf('edge');
  const names = Object.keys(tags);
  const states = { ...Object.fromEntries(names.map((name) => [name, 'right'])), grams: 'wrong' };

  find('source').innerHTML = code(source.trimEnd());
  find('stones').innerHTML = names
    .map((name) => `<button type="button" data-tag="${name}">
      ${picture(paperTag())}<span>${name}</span>
      <i class="sr-only"></i><small></small></button>`)
    .concat(`<div data-bench>${picture(roughStone() + carvedDisc())}
      <span></span><small></small></div>`)
    .join('');

  function draw() {
    const result = results[names.map((name) => states[name]).join(',')];
    const raised = result.state === 'raised';

    root.querySelectorAll('[data-tag]').forEach((button) => {
      const name = button.dataset.tag;
      const state = states[name];
      button.dataset.state = state;
      button.classList.toggle('off', state !== 'right');
      button.querySelector('text').textContent = tags[name][state] ?? '';
      button.querySelector('small').textContent = TAG_STATUS[state](TAG_TYPE[name]);
      button.querySelector('.sr-only').textContent = tags[name][state] ?? '';
    });

    find('bench').classList.toggle('off', raised);
    find('bench').querySelector('span').textContent = raised ? 'still rough' : 'carved';
    find('bench').querySelector('small').textContent = raised ? 'Jade never saw it' : 'one gram lighter';

    root.classList.toggle('bad', raised);
    find('verdict').textContent = raised ? 'raises' : 'returns';
    find('output').innerHTML = `${code(result.call)}\n${commentLine(describe(result), raised)}`;
  }

  root.addEventListener('click', (event) => {
    const name = event.target.closest('[data-tag]')?.dataset.tag;
    if (!name) return;
    states[name] = NEXT[states[name]];
    draw();
  });

  draw();
}

const CALL_LABEL = {
  'Carving::Internal.halve': 'task',
  'Carving.halve': 'run',
  'Carving.halve!': 'run!<span class="sr-only"> with a bang</span>',
};

const CALL_STATUS = {
  marked: () => 'marked, not cut',
  ok: ({ value }) => `cut, returns ${value}`,
  err: ({ value }) => `returns ${value}`,
  raised: () => 'cracked, raises',
};

const block = () => `<g class="block">${stone('rectangle')}
  <path d="M110 28V152" stroke="#FFF6E2" stroke-width="3" stroke-dasharray="9 6"/></g>`;

let pieces = 0;

function piece(position, points, className = '') {
  const id = `piece-${pieces++}`;

  return `<g class="${position}"><clipPath id="${id}"><polygon points="${points}"/></clipPath>
    <g clip-path="url(#${id})">${stone('rectangle', className)}</g></g>`;
}

const halves = () => `<g class="halves">
  ${piece('left', '0,0 109,0 109,176 0,176')}
  ${piece('right', '111,0 220,0 220,176 111,176')}
</g>`;

const crackedBlock = () => `<g class="cracked">
  ${piece('left', '0,0 88,0 88,38 74,70 96,96 78,142 78,176 0,176', 'wrong')}
  ${piece('middle', '88,0 130,0 130,38 118,74 138,104 116,142 116,176 78,176 78,142 96,96 74,70 88,38', 'wrong')}
  ${piece('right', '130,0 220,0 220,176 116,176 116,142 138,104 118,74 130,38', 'wrong')}
</g>`;

function shake(node) {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  node.animate({ transform: ['none', 'rotate(-3deg)', 'rotate(3deg)', 'none'] }, { duration: 260 });
}

function mountEffects({ code }) {
  const { root, find } = finder('effects');
  const results = dataOf('effects');
  const calls = Object.keys(results.on);
  const touched = new Set();
  let water = 'on';

  find('stones').innerHTML = calls
    .map((call) => `<button type="button" data-call="${call}">
      ${picture(block() + halves() + crackedBlock())}
      <span>${CALL_LABEL[call]}</span><small></small></button>`)
    .concat(`<button type="button" data-water>
      ${picture(stone('drop', 'right') + stone('drop', 'wrong'))}
      <span>water</span><small></small></button>`)
    .join('');

  function draw() {
    root.querySelectorAll('[data-call]').forEach((button) => {
      const { call } = button.dataset;
      const result = results[water][call];
      const state = touched.has(call) ? result.state : 'marked';
      button.dataset.state = state;
      button.classList.toggle('off', ['err', 'raised'].includes(state));
      button.querySelector('small').textContent = touched.has(call)
        ? CALL_STATUS[state](result)
        : 'touch it';
    });

    find('water').dataset.state = water;
    find('water').classList.toggle('off', water === 'off');
    find('water').querySelector('small').textContent = water;

    find('output').innerHTML = calls
      .map((call) => {
        const result = results[water][call];
        const line = touched.has(call)
          ? commentLine(describe(result), result.state === 'raised')
          : commentLine('#', false);
        return `${code(`${call}(120)`)}\n${line}`;
      })
      .join('\n\n');
  }

  root.addEventListener('click', (event) => {
    const button = event.target.closest('button');
    if (!button) return;

    if ('water' in button.dataset) {
      water = water === 'on' ? 'off' : 'on';
      draw();
      return;
    }

    touched.add(button.dataset.call);
    draw();
    if (button.dataset.state === 'marked') shake(button.querySelector('.block'));
  });

  draw();
}

export function mountToys(highlight) {
  [mountWall, mountCases, mountEdge, mountEffects].forEach((mount) => {
    try {
      mount(highlight);
    } catch (error) {
      reportError(error);
    }
  });
}
