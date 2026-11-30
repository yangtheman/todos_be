// Entity layer: the Todo and its business rules. No HTTP, JSON, or storage here.

export const TITLE_MAX_LENGTH = 200;
export const DESCRIPTION_MAX_LENGTH = 2000;

export class ValidationError extends Error {
  override name = 'ValidationError';
}

export type TodoChanges = {
  title?: string;
  description?: string;
  completed?: boolean;
};

// Counts code points so an emoji counts as one character, not two UTF-16 units.
const length = (s: string): number => [...s].length;

function validTitle(raw: string): string {
  const title = raw.trim();
  if (title.length === 0) throw new ValidationError('title must not be blank');
  if (length(title) > TITLE_MAX_LENGTH) {
    throw new ValidationError(`title must be at most ${TITLE_MAX_LENGTH} characters`);
  }
  return title;
}

function validDescription(raw: string): string {
  if (length(raw) > DESCRIPTION_MAX_LENGTH) {
    throw new ValidationError(`description must be at most ${DESCRIPTION_MAX_LENGTH} characters`);
  }
  return raw;
}

export class Todo {
  readonly id: number;
  title: string;
  description: string;
  completed: boolean;
  readonly createdAt: Date;
  updatedAt: Date;

  private constructor(id: number, title: string, description: string, now: Date) {
    this.id = id;
    this.title = title;
    this.description = description;
    this.completed = false;
    this.createdAt = now;
    this.updatedAt = now;
  }

  // Takes an id source instead of an id so ids are drawn only after the input passes validation;
  // rejected requests must not consume ids (API.md: ids are never reused).
  static create(nextId: () => number, title: string, description: string, now: Date): Todo {
    const validatedTitle = validTitle(title);
    const validatedDescription = validDescription(description);
    return new Todo(nextId(), validatedTitle, validatedDescription, now);
  }

  // Validates every field before assigning any, so a rejected change leaves the todo untouched.
  update(changes: TodoChanges, now: Date): void {
    const title = changes.title === undefined ? this.title : validTitle(changes.title);
    const description =
      changes.description === undefined ? this.description : validDescription(changes.description);
    this.title = title;
    this.description = description;
    if (changes.completed !== undefined) this.completed = changes.completed;
    this.updatedAt = now;
  }
}
