// Value objects: immutable, compared by value, and valid by construction.
import { InvalidTodo } from './errors.ts';

// Counts code points so an emoji counts as one character, not two UTF-16 units.
const length = (s: string): number => [...s].length;

export class TodoId {
  readonly #value: number;

  constructor(value: number) {
    if (!Number.isSafeInteger(value) || value < 1) {
      throw new InvalidTodo('id must be a positive integer');
    }
    this.#value = value;
  }

  get value(): number {
    return this.#value;
  }

  equals(other: TodoId): boolean {
    return this.#value === other.#value;
  }
}

export class Title {
  static readonly MAX_LENGTH = 200;
  readonly #value: string;

  constructor(raw: string) {
    const value = raw.trim();
    if (value.length === 0) throw new InvalidTodo('title must not be blank');
    if (length(value) > Title.MAX_LENGTH) {
      throw new InvalidTodo(`title must be at most ${Title.MAX_LENGTH} characters`);
    }
    this.#value = value;
  }

  get value(): string {
    return this.#value;
  }

  equals(other: Title): boolean {
    return this.#value === other.#value;
  }
}

export class Description {
  static readonly MAX_LENGTH = 2000;
  readonly #value: string;

  constructor(raw: string) {
    if (length(raw) > Description.MAX_LENGTH) {
      throw new InvalidTodo(`description must be at most ${Description.MAX_LENGTH} characters`);
    }
    this.#value = raw;
  }

  get value(): string {
    return this.#value;
  }

  equals(other: Description): boolean {
    return this.#value === other.#value;
  }
}
