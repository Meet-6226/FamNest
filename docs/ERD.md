# Entity relationships

The diagram follows identity, audience, attachments and reminders through the pilot. Auxiliary tables, key constraints and deletion rules are in [the schema](DATABASE.md).

```mermaid
erDiagram
 AUTH_USERS ||--o| PROFILES : identifies
 PROFILES ||--o{ FAMILY_MEMBERS : joins
 FAMILIES ||--|{ FAMILY_MEMBERS : contains
 PROFILES ||--o{ FAMILIES : owns
 FAMILIES ||--o{ FAMILY_INVITATIONS : issues
 PROFILES ||--o{ DOCUMENTS : owns
 PROFILES ||--o{ HEALTH_RECORDS : owns
 DOCUMENTS ||--o{ DOCUMENT_PERMISSIONS : grants
 FAMILY_MEMBERS ||--o{ DOCUMENT_PERMISSIONS : receives
 HEALTH_RECORDS ||--o{ HEALTH_RECORD_PERMISSIONS : grants
 FAMILY_MEMBERS ||--o{ HEALTH_RECORD_PERMISSIONS : receives
 DOCUMENTS ||--o{ DOCUMENT_FILES : contains
 FILE_OBJECTS ||--o| DOCUMENT_FILES : backs
 HEALTH_RECORDS ||--o{ HEALTH_RECORD_ATTACHMENTS : contains
 FILE_OBJECTS ||--o| HEALTH_RECORD_ATTACHMENTS : backs
 HEALTH_RECORDS o|--o{ HEALTH_APPOINTMENTS : relates
 FAMILIES o|--o{ TASKS : scopes
 RECURRING_TASK_RULES o|--o{ TASKS : generates
 TASKS ||--o{ TASK_ASSIGNMENTS : assigns
 TASKS ||--o{ TASK_COMPLETION_HISTORY : records
 FAMILIES ||--o{ SHOPPING_LISTS : maintains
 SHOPPING_LISTS ||--o{ SHOPPING_ITEMS : contains
 FAMILIES ||--o{ ASSETS : maintains
 ASSETS ||--o{ ASSET_WARRANTIES : covers
 ASSETS ||--o{ SERVICE_RECORDS : tracks
 ASSETS ||--o{ MAINTENANCE_SCHEDULES : schedules
 ASSET_WARRANTIES o|--o{ REMINDERS : triggers
 TASKS o|--o{ REMINDERS : triggers
 CALENDAR_EVENTS o|--o{ REMINDERS : triggers
 PROFILES ||--o{ REMINDERS : receives
 REMINDERS ||--o{ REMINDER_DELIVERIES : dispatches
 REMINDERS ||--o| NOTIFICATIONS : creates
 PROFILES ||--o{ DEVICE_TOKENS : registers
```
