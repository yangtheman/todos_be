// Domain events: facts the Todo aggregate records when its behavior runs.

type Base = { readonly todoId: number; readonly occurredAt: Date };

export type TodoCreated = Base & { readonly type: 'TodoCreated'; readonly title: string };
export type TodoRenamed = Base & { readonly type: 'TodoRenamed'; readonly title: string };
export type TodoCompleted = Base & { readonly type: 'TodoCompleted' };
export type TodoReopened = Base & { readonly type: 'TodoReopened' };
export type TodoDeleted = Base & { readonly type: 'TodoDeleted' };

export type TodoEvent = TodoCreated | TodoRenamed | TodoCompleted | TodoReopened | TodoDeleted;
