/**
 * Чистые проверки Lua: диалект Factorio 2.x (патченная 5.2), повторные
 * подписки и отдельно — комментарии. Строки и комментарии распознаются
 * одним лексером с сохранением исходных смещений.
 */

import { error, type Problem } from './problems.ts';

export interface LuaDialectRule {
  readonly id: string;
  /** Обязательно с флагом `g`: ищем все вхождения, не первое. */
  readonly pattern: RegExp;
  readonly message: string;
}

/**
 * Конструкции, которых в Lua 5.2 нет или которые из него убраны.
 *
 * `~` без `=` — побитовые xor и not из 5.3; `~=` это «не равно» и
 * существует с 5.1, поэтому исключён явно.
 */
export const LUA_DIALECT_RULES: readonly LuaDialectRule[] = [
  {
    id: 'integer-division',
    pattern: /\/\//g,
    message: 'целочисленное деление `//` появилось в Lua 5.3 — используй math.floor(a / b)',
  },
  {
    id: 'bitwise-operator',
    pattern: /<<|>>|&|\||~(?!=)/g,
    message: 'побитовые операторы появились в Lua 5.3 — используй библиотеку bit32',
  },
  {
    id: 'integer-math',
    pattern: /\bmath\.(?:type|ult|tointeger|maxinteger|mininteger)\b/g,
    message: 'целочисленный подраздел math появился в Lua 5.3',
  },
  {
    id: 'table-move',
    pattern: /\btable\.move\b/g,
    message: '`table.move` появился в Lua 5.3',
  },
  {
    id: 'string-pack',
    pattern: /\bstring\.(?:pack|unpack|packsize)\b/g,
    message: '`string.pack` и соседи появились в Lua 5.3',
  },
  {
    id: 'utf8-library',
    pattern: /\butf8\./g,
    message: 'библиотека utf8 появилась в Lua 5.3',
  },
  {
    id: 'variable-attribute',
    pattern: /<\s*(?:const|close)\s*>/g,
    message: 'атрибуты <const> и <close> появились в Lua 5.4',
  },
  {
    id: 'coroutine-close',
    pattern: /\bcoroutine\.close\b/g,
    message: '`coroutine.close` появился в Lua 5.4',
  },
  {
    id: 'removed-in-5-2',
    pattern: /\b(?:setfenv|getfenv|loadstring|newproxy)\s*\(/g,
    message: 'функция убрана в Lua 5.2 и в игре не существует',
  },
  {
    id: 'global-unpack',
    pattern: /(?<![\w.])unpack\s*\(/g,
    message: 'глобальный `unpack` убран в Lua 5.2 — используй table.unpack',
  },
];

/** Незакрытая кавычка обрывается на первом неэкранированном переводе строки. */
function shortStringEnd(text: string, start: number): number {
  const quote = text[start];
  for (let i = start + 1; i < text.length; i += 1) {
    const ch = text[i];
    if (ch === quote) return i + 1;
    if (ch === '\n' || ch === '\r') return i;
    if (ch !== '\\') continue;

    i += 1;
    if (text[i] === 'z') {
      // В Lua 5.2 \z поглощает все следующие пробельные символы, включая переводы строк.
      while (/[ \t\v\f\r\n]/.test(text.charAt(i + 1))) i += 1;
    } else if (text.startsWith('\r\n', i) || text.startsWith('\n\r', i)) {
      i += 1;
    }
  }
  return text.length;
}

function* stringsAndComments(text: string) {
  // Первая группа — уровень длинной скобки сразу после --, вторая — у строки.
  const opener = /--(?:\[(=*)\[)?|\[(=*)\[|["']/g;
  const lineEnd = /[\r\n]/g;
  let match: RegExpExecArray | null;
  while ((match = opener.exec(text)) !== null) {
    const isComment = match[0].startsWith('--');
    const equals = match[1] ?? match[2];
    let end: number;

    if (equals !== undefined) {
      const close = `]${equals}]`;
      const at = text.indexOf(close, opener.lastIndex);
      end = at === -1 ? text.length : at + close.length;
    } else if (isComment) {
      lineEnd.lastIndex = opener.lastIndex;
      end = lineEnd.exec(text)?.index ?? text.length;
    } else {
      end = shortStringEnd(text, match.index);
    }

    opener.lastIndex = end;
    yield { start: match.index, end, isComment };
  }
}

/** Заменяет строки и комментарии пробелами, сохраняя смещения и переводы строк. */
export function blankStringsAndComments(text: string): string {
  const parts: string[] = [];
  let previousEnd = 0;
  for (const { start, end } of stringsAndComments(text)) {
    parts.push(text.slice(previousEnd, start), text.slice(start, end).replace(/[^\r\n]/g, ' '));
    previousEnd = end;
  }
  parts.push(text.slice(previousEnd));
  return parts.join('');
}

/** Lua считает LF, CR, CRLF и LFCR одним переводом строки. */
function countLineBreaks(text: string): number {
  return text.match(/\r\n|\n\r|[\r\n]/g)?.length ?? 0;
}

/** Одна ошибка на начало каждого комментария, независимо от его длины. */
export function scanLuaComments(file: string, text: string): Problem[] {
  const problems: Problem[] = [];
  let previousStart = 0;
  let line = 1;
  for (const { start, isComment } of stringsAndComments(text)) {
    if (!isComment) continue;
    line += countLineBreaks(text.slice(previousStart, start));
    previousStart = start;
    problems.push(error(file, '[lua-comment] комментарии в Lua-файлах запрещены', line));
  }
  return problems;
}

/**
 * Игра держит один обработчик на событие на мод: вторая подписка
 * `script.on_event` на то же событие заменяет первую молча (факт движка —
 * engine-ui-simulations). Событие — первое выражение вызова; два вызова с
 * одним выражением в одном файле — ошибка. Имя-строка берётся из исходника
 * по тому же смещению (вычистка сохраняет длину); список событий
 * различается по первому элементу.
 */
const ON_EVENT_CALL = /(\bscript\.on_event\s*\()([^,]+),/g;

function duplicateEventHandlers(file: string, text: string, code: string): Problem[] {
  const problems: Problem[] = [];
  const first = new Map<string, number>();
  const pattern = new RegExp(ON_EVENT_CALL.source, 'g');
  let match: RegExpExecArray | null;
  while ((match = pattern.exec(code)) !== null) {
    const expression = match[2] ?? '';
    const start = match.index + (match[1]?.length ?? 0);
    // Вычистка сохраняет длину: имя берётся из исходника по тому же смещению.
    const event = text.slice(start, start + expression.length).trimStart().replace(/\s+/g, '');
    if (event === '') continue;
    const line = 1 + countLineBreaks(code.slice(0, match.index));
    const seen = first.get(event);
    if (seen === undefined) {
      first.set(event, line);
    } else {
      problems.push(
        error(
          file,
          `[duplicate-event-handler] повторная подписка на ${event} заменяет обработчик строки ${seen}: игра держит один обработчик на событие на мод — соберите шаги в одну функцию`,
          line,
        ),
      );
    }
  }
  return problems;
}

/**
 * Находки по одному файлу. Одно правило — одна находка на строку: повтор на
 * той же строке ничего не добавляет к пониманию.
 */
export function scanLuaDialect(file: string, text: string): Problem[] {
  const code = blankStringsAndComments(text);
  const problems: Problem[] = [];
  const seen = new Set<string>();

  for (const rule of LUA_DIALECT_RULES) {
    const pattern = new RegExp(rule.pattern.source, 'g');
    let match: RegExpExecArray | null;
    while ((match = pattern.exec(code)) !== null) {
      const line = 1 + countLineBreaks(code.slice(0, match.index));
      const key = `${rule.id}:${line}`;
      if (seen.has(key)) continue;
      seen.add(key);
      problems.push(error(file, `[${rule.id}] ${rule.message}`, line));
      if (match[0] === '') pattern.lastIndex += 1;
    }
  }
  problems.push(...duplicateEventHandlers(file, text, code));

  return problems.sort((a, b) => (a.line ?? 0) - (b.line ?? 0));
}
