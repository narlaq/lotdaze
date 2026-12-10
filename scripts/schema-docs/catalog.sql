-- =============================================================================
-- catalog.sql — everything docs/schema is built from, as one JSON document.
-- Read-only: it only looks at the system catalog. Run against a database that has every migration
-- applied (CI's throwaway Postgres, or the hosted project's SQL Editor to see the raw JSON):
--     psql -X -At -f scripts/schema-docs/catalog.sql > catalog.json
-- scripts/schema-docs/build.py runs it and writes the Markdown.
-- Covers the schemas the project owns: public (the API), private (helpers), pbs (Proper BoltStack).
-- =============================================================================
WITH our_schema AS
(
    SELECT
        pg_namespace.oid AS schema_oid
        , pg_namespace.nspname AS schema_name
    FROM pg_namespace
    WHERE pg_namespace.nspname IN ('public', 'private', 'pbs')
)
-- Objects an extension created (PostGIS-style helpers and the like) aren't ours to document.
, extension_member AS
(
    SELECT pg_depend.objid AS object_oid
    FROM pg_depend
    WHERE pg_depend.deptype = 'e'
)
, api_role AS
(
    SELECT pg_roles.rolname AS role_name
    FROM pg_roles
    WHERE pg_roles.rolname IN ('anon', 'authenticated')
)
, relation AS
(
    SELECT
        pg_class.oid AS relation_oid
        , our_schema.schema_name
        , pg_class.relname AS relation_name
        , CASE pg_class.relkind
            WHEN 'v' THEN 'view'
            WHEN 'm' THEN 'materialized view'
            ELSE 'table'
          END AS relation_kind
        , pg_class.relrowsecurity AS has_rls
        , OBJ_DESCRIPTION(pg_class.oid, 'pg_class') AS relation_comment
        , pg_class.reloptions AS relation_options
    FROM
        pg_class
        INNER JOIN our_schema ON our_schema.schema_oid = pg_class.relnamespace
    WHERE
        pg_class.relkind IN ('r', 'p', 'v', 'm')
        AND NOT EXISTS
        (
            SELECT 1
            FROM extension_member
            WHERE extension_member.object_oid = pg_class.oid
        )
)
, relation_column AS
(
    SELECT
        pg_attribute.attrelid AS relation_oid
        , JSON_AGG
          (
              JSON_BUILD_OBJECT
              (
                  'name', pg_attribute.attname
                  , 'type', FORMAT_TYPE(pg_attribute.atttypid, pg_attribute.atttypmod)
                  , 'not_null', pg_attribute.attnotnull
                  , 'default', PG_GET_EXPR(column_default.adbin, column_default.adrelid)
                  , 'identity', NULLIF ( CAST ( pg_attribute.attidentity AS TEXT ), '' )
                  , 'comment', COL_DESCRIPTION(pg_attribute.attrelid, pg_attribute.attnum)
              )
              ORDER BY pg_attribute.attnum
          ) AS columns
    FROM
        pg_attribute
        INNER JOIN relation ON relation.relation_oid = pg_attribute.attrelid
        LEFT JOIN pg_attrdef column_default ON column_default.adrelid = pg_attribute.attrelid
            AND column_default.adnum = pg_attribute.attnum
    WHERE
        pg_attribute.attnum > 0
        AND NOT pg_attribute.attisdropped
    GROUP BY
        pg_attribute.attrelid
)
-- Primary keys, uniques, checks and foreign keys, with their column names spelled out.
, relation_constraint AS
(
    SELECT
        pg_constraint.conrelid AS relation_oid
        , JSON_AGG
          (
              JSON_BUILD_OBJECT
              (
                  'name', pg_constraint.conname
                  , 'kind', pg_constraint.contype
                  , 'columns',
                  (
                      SELECT JSON_AGG(key_column.attname ORDER BY key_position.ordinality)
                      FROM
                          UNNEST(pg_constraint.conkey) WITH ORDINALITY key_position (attnum, ordinality)
                          INNER JOIN pg_attribute key_column ON key_column.attrelid = pg_constraint.conrelid
                              AND key_column.attnum = key_position.attnum
                  )
                  , 'ref_schema', referenced_schema.nspname
                  , 'ref_table', referenced_table.relname
                  , 'ref_columns',
                  (
                      SELECT JSON_AGG(referenced_column.attname ORDER BY referenced_position.ordinality)
                      FROM
                          UNNEST(pg_constraint.confkey) WITH ORDINALITY referenced_position (attnum, ordinality)
                          INNER JOIN pg_attribute referenced_column ON referenced_column.attrelid = pg_constraint.confrelid
                              AND referenced_column.attnum = referenced_position.attnum
                  )
                  , 'on_delete', CASE pg_constraint.confdeltype
                        WHEN 'c' THEN 'cascade'
                        WHEN 'n' THEN 'set null'
                        WHEN 'd' THEN 'set default'
                        WHEN 'r' THEN 'restrict'
                        ELSE NULL
                    END
                  , 'definition', PG_GET_CONSTRAINTDEF(pg_constraint.oid)
              )
              ORDER BY pg_constraint.contype, pg_constraint.conname
          ) AS constraints
    FROM
        pg_constraint
        INNER JOIN relation ON relation.relation_oid = pg_constraint.conrelid
        LEFT JOIN pg_class referenced_table ON referenced_table.oid = pg_constraint.confrelid
        LEFT JOIN pg_namespace referenced_schema ON referenced_schema.oid = referenced_table.relnamespace
    WHERE pg_constraint.contype IN ('p', 'u', 'c', 'f')
    GROUP BY
        pg_constraint.conrelid
)
-- Which tables and columns each view reads (exact: Postgres records it when the view is created).
, view_source AS
(
    SELECT
        pg_rewrite.ev_class AS relation_oid
        , JSON_AGG
          (
              DISTINCT JSONB_BUILD_OBJECT
              (
                  'schema', source_schema.nspname
                  , 'table', source_table.relname
                  , 'column', source_column.attname
              )
          ) AS sources
    FROM
        pg_rewrite
        INNER JOIN relation ON relation.relation_oid = pg_rewrite.ev_class
        INNER JOIN pg_depend ON pg_depend.classid = CAST ( 'pg_rewrite' AS REGCLASS )
            AND pg_depend.objid = pg_rewrite.oid
            AND pg_depend.refclassid = CAST ( 'pg_class' AS REGCLASS )
            AND pg_depend.refobjid <> pg_rewrite.ev_class
        INNER JOIN pg_class source_table ON source_table.oid = pg_depend.refobjid
        INNER JOIN pg_namespace source_schema ON source_schema.oid = source_table.relnamespace
        LEFT JOIN pg_attribute source_column ON source_column.attrelid = pg_depend.refobjid
            AND source_column.attnum = pg_depend.refobjsubid
    WHERE relation.relation_kind <> 'table'
    GROUP BY
        pg_rewrite.ev_class
)
, relation_trigger AS
(
    SELECT
        pg_trigger.tgrelid AS relation_oid
        , JSON_AGG
          (
              JSON_BUILD_OBJECT
              (
                  'name', pg_trigger.tgname
                  , 'function_schema', function_schema.nspname
                  , 'function', trigger_function.proname
                  , 'definition', PG_GET_TRIGGERDEF(pg_trigger.oid)
              )
              ORDER BY pg_trigger.tgname
          ) AS triggers
    FROM
        pg_trigger
        INNER JOIN relation ON relation.relation_oid = pg_trigger.tgrelid
        INNER JOIN pg_proc trigger_function ON trigger_function.oid = pg_trigger.tgfoid
        INNER JOIN pg_namespace function_schema ON function_schema.oid = trigger_function.pronamespace
    WHERE NOT pg_trigger.tgisinternal
    GROUP BY
        pg_trigger.tgrelid
)
, relation_policy AS
(
    SELECT
        pg_policy.polrelid AS relation_oid
        , JSON_AGG
          (
              JSON_BUILD_OBJECT
              (
                  'name', pg_policy.polname
                  , 'command', CASE pg_policy.polcmd
                        WHEN 'r' THEN 'SELECT'
                        WHEN 'a' THEN 'INSERT'
                        WHEN 'w' THEN 'UPDATE'
                        WHEN 'd' THEN 'DELETE'
                        ELSE 'ALL'
                    END
                  , 'roles',
                  (
                      SELECT JSON_AGG
                      (
                          CASE
                              WHEN policy_role.role_oid = 0 THEN 'public'
                              ELSE CAST ( CAST ( policy_role.role_oid AS REGROLE ) AS TEXT )
                          END
                      )
                      FROM UNNEST(pg_policy.polroles) policy_role (role_oid)
                  )
                  , 'using', PG_GET_EXPR(pg_policy.polqual, pg_policy.polrelid)
                  , 'with_check', PG_GET_EXPR(pg_policy.polwithcheck, pg_policy.polrelid)
              )
              ORDER BY pg_policy.polname
          ) AS policies
    FROM
        pg_policy
        INNER JOIN relation ON relation.relation_oid = pg_policy.polrelid
    GROUP BY
        pg_policy.polrelid
)
-- What the app's roles may do with each table or view directly (most writes go through functions).
, relation_grant AS
(
    SELECT
        relation.relation_oid
        , JSON_OBJECT_AGG
          (
              api_role.role_name
              ,
              (
                  SELECT JSON_AGG(privilege.privilege_name ORDER BY privilege.sort_order)
                  FROM
                  (
                      VALUES
                          ('SELECT', 1)
                          , ('INSERT', 2)
                          , ('UPDATE', 3)
                          , ('DELETE', 4)
                  ) privilege (privilege_name, sort_order)
                  WHERE HAS_TABLE_PRIVILEGE(api_role.role_name, relation.relation_oid, privilege.privilege_name)
              )
          ) AS grants
    FROM
        relation
        CROSS JOIN api_role
    GROUP BY
        relation.relation_oid
)
, routine AS
(
    SELECT
        JSON_AGG
        (
            JSON_BUILD_OBJECT
            (
                'schema', our_schema.schema_name
                , 'name', pg_proc.proname
                , 'arguments', PG_GET_FUNCTION_IDENTITY_ARGUMENTS(pg_proc.oid)
                , 'returns', PG_GET_FUNCTION_RESULT(pg_proc.oid)
                , 'language', routine_language.lanname
                , 'security_definer', pg_proc.prosecdef
                , 'volatility', pg_proc.provolatile
                , 'comment', OBJ_DESCRIPTION(pg_proc.oid, 'pg_proc')
                , 'anon', COALESCE
                  (
                      (
                          SELECT HAS_FUNCTION_PRIVILEGE(api_role.role_name, pg_proc.oid, 'EXECUTE')
                          FROM api_role
                          WHERE api_role.role_name = 'anon'
                      )
                      , FALSE
                  )
                , 'authenticated', COALESCE
                  (
                      (
                          SELECT HAS_FUNCTION_PRIVILEGE(api_role.role_name, pg_proc.oid, 'EXECUTE')
                          FROM api_role
                          WHERE api_role.role_name = 'authenticated'
                      )
                      , FALSE
                  )
                , 'body', pg_proc.prosrc
            )
            ORDER BY our_schema.schema_name, pg_proc.proname, PG_GET_FUNCTION_IDENTITY_ARGUMENTS(pg_proc.oid)
        ) AS routines
    FROM
        pg_proc
        INNER JOIN our_schema ON our_schema.schema_oid = pg_proc.pronamespace
        INNER JOIN pg_language routine_language ON routine_language.oid = pg_proc.prolang
    WHERE
        pg_proc.prokind IN ('f', 'p')
        AND NOT EXISTS
        (
            SELECT 1
            FROM extension_member
            WHERE extension_member.object_oid = pg_proc.oid
        )
)
SELECT JSON_BUILD_OBJECT
(
    'relations',
    (
        SELECT JSON_AGG
        (
            JSON_BUILD_OBJECT
            (
                'schema', relation.schema_name
                , 'name', relation.relation_name
                , 'kind', relation.relation_kind
                , 'rls', relation.has_rls
                , 'comment', relation.relation_comment
                , 'options', relation.relation_options
                , 'columns', relation_column.columns
                , 'constraints', COALESCE ( relation_constraint.constraints, CAST ( '[]' AS JSON ) )
                , 'sources', COALESCE ( view_source.sources, CAST ( '[]' AS JSON ) )
                , 'triggers', COALESCE ( relation_trigger.triggers, CAST ( '[]' AS JSON ) )
                , 'policies', COALESCE ( relation_policy.policies, CAST ( '[]' AS JSON ) )
                , 'grants', relation_grant.grants
            )
            ORDER BY relation.schema_name, relation.relation_name
        )
        FROM
            relation
            LEFT JOIN relation_column ON relation_column.relation_oid = relation.relation_oid
            LEFT JOIN relation_constraint ON relation_constraint.relation_oid = relation.relation_oid
            LEFT JOIN view_source ON view_source.relation_oid = relation.relation_oid
            LEFT JOIN relation_trigger ON relation_trigger.relation_oid = relation.relation_oid
            LEFT JOIN relation_policy ON relation_policy.relation_oid = relation.relation_oid
            LEFT JOIN relation_grant ON relation_grant.relation_oid = relation.relation_oid
    )
    , 'routines', (SELECT routine.routines FROM routine)
) AS catalog;
