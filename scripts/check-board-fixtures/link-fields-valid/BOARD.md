# Board

Fixture: the link fields of a record of a roadmap step, next to a record without them.

## Tasks

### old-task
- Type: task
- Area: domain
- Order: 10
- Source: fixture
- Problem: A record from before the link fields.
- Done when: it is closed.
- Refs: `Foo.bar`.

### step-task
- Type: task
- Area: iosApp, androidApp
- Order: 20
- Source: fixture
- Problem: A record of a roadmap step.
- Done when: it is closed.
- Refs: `Foo.bar`.
- Roadmap step: P1
- Design ids: route, tracking-screen
- Epic: route-redesign

### step-task-no-epic
- Type: task
- Area: domain
- Order: 30
- Source: fixture
- Problem: A record of a roadmap step with no design and no plan yet.
- Done when: it is closed.
- Refs: `Foo.bar`.
- Roadmap step: `W12`
