// Reads A2UI's Express form. Claude slips now and then, so a missing comma or a colon for an equals sign is read as meant.

export type Value = string | number | boolean | null | Value[] | Call | Name | Fields;
export class Call {
  constructor(
    readonly name: string,
    readonly values: Value[],
    readonly named: Map<string, Value>,
  ) {}
}
/** Stands for the value written elsewhere under this name. */
export class Name {
  constructor(readonly of: string) {}
}
export class Fields {
  constructor(readonly values: Map<string, Value>) {}
}
export class Unreadable extends Error {
  override name = "Unreadable";
}

const DEEPEST = 60;

/** What each name stands for, and the values without one. */
export function read(source: string): { names: Map<string, Value>; nameless: Value[] } {
  const reader = new Reader(source);
  const names = new Map<string, Value>();
  const nameless: Value[] = [];
  while (!reader.isAtEnd) {
    const [name, value] = reader.statement();
    if (name === undefined) nameless.push(value);
    else names.set(name, value);
  }
  return { names, nameless };
}

class Reader {
  private at = 0;
  private depth = 0;

  constructor(private readonly source: string) {
    this.skip();
  }

  get isAtEnd(): boolean {
    return this.at >= this.source.length;
  }

  statement(): [string | undefined, Value] {
    const [, name] = this.match(/([\p{L}_][\p{L}\p{N}_]*)\s*=/uy) ?? [];
    return [name, this.value()];
  }

  private value(): Value {
    if (this.depth >= DEEPEST) throw new Unreadable("Too deep");
    this.depth += 1;
    const value = this.any();
    this.depth -= 1;
    return value;
  }

  private any(): Value {
    if (this.source[this.at] === '"') return this.words();
    const [number] = this.match(/-?\d+(?:\.\d+)?/y) ?? [];
    if (number !== undefined) return Number(number);
    if (this.match(/\[/y)) return this.list("]");
    if (this.match(/\{/y)) return this.fields();
    const name = this.word();
    if (name === "true" || name === "false") return name === "true";
    if (name === "null") return null;
    return this.match(/\(/y) ? this.call(name) : new Name(name);
  }

  private list(end: string): Value[] {
    const values: Value[] = [];
    this.until(end, () => values.push(this.value()));
    return values;
  }

  private fields(): Fields {
    const values = new Map<string, Value>();
    this.until("}", () => {
      const key = this.source[this.at] === '"' ? this.words() : this.word();
      if (!this.match(/:/y)) throw this.expected(":");
      values.set(key, this.value());
    });
    return new Fields(values);
  }

  private call(name: string): Call {
    const values: Value[] = [];
    const named = new Map<string, Value>();
    this.until(")", () => {
      const [, key] = this.match(/([\p{L}_][\p{L}\p{N}_]*)\s*(?:[=:]|(?="))/uy) ?? [];
      if (key === undefined) values.push(this.value());
      else named.set(key, this.value());
    });
    return new Call(name, values, named);
  }

  private word(): string {
    const [word] = this.match(/[\p{L}_][\p{L}\p{N}_]*/uy) ?? [];
    if (word === undefined) throw this.expected("a name");
    return word;
  }

  private words(): string {
    const [, words] = this.match(/"((?:[^"\\]|\\.)*)"/suy) ?? [];
    if (words === undefined) throw this.expected('"');
    return words.replaceAll(/\\(.)/gsu, (_, mark: string) => (mark === "n" ? "\n" : mark));
  }

  private until(end: string, each: () => void): void {
    while (this.source[this.at] !== end) {
      if (this.isAtEnd) throw this.expected(end);
      each();
    }
    this.at += 1;
    this.skip();
  }

  /** Takes what the pattern, which must be sticky, finds right here. */
  private match(pattern: RegExp): RegExpExecArray | null {
    pattern.lastIndex = this.at;
    const found = pattern.exec(this.source);
    if (found) {
      this.at += found[0].length;
      this.skip();
    }
    return found;
  }

  /** A comma says no more than the space around it. */
  private skip(): void {
    while (/[\s;,]/.test(this.source[this.at] ?? "")) this.at += 1;
  }

  private expected(what: string): Unreadable {
    return new Unreadable(`Expected ${what} at ${this.at}`);
  }
}
