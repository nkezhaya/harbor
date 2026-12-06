defmodule Harbor.Migration.V01 do
  @moduledoc false

  use Ecto.Migration

  def up(%{prefix: prefix, quoted_prefix: quoted}) do
    execute "CREATE EXTENSION IF NOT EXISTS pg_trgm"
    execute "CREATE EXTENSION IF NOT EXISTS tcn"
    execute "CREATE EXTENSION IF NOT EXISTS citext"

    execute "CREATE SCHEMA IF NOT EXISTS #{quoted}"
    execute(Money.DDL.create_money_with_currency())

    ## Tax Codes

    create table(:tax_codes, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :description, :text, null: false
      add :provider, :string, null: false
      add :provider_ref, :string, null: false

      add :position, :integer, null: false, generated: "ALWAYS AS IDENTITY"

      add :effective_at, :timestamptz
      add :ended_at, :timestamptz

      timestamps(type: :timestamptz)
    end

    create constraint(:tax_codes, :check_effective_window,
             check: "(effective_at IS NULL OR ended_at IS NULL OR effective_at <= ended_at)",
             prefix: prefix
           )

    create unique_index(:tax_codes, [:provider, :provider_ref], prefix: prefix)
    create index(:tax_codes, [:position], prefix: prefix)

    ## Brands

    create table(:brands, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :logo_path, :string
      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create unique_index(:brands, [:name], prefix: prefix)
    create unique_index(:brands, [:slug], prefix: prefix)
    create constraint(:brands, :position_gte_zero, check: "position >= 0", prefix: prefix)

    ## Product Types

    create table(:product_types, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :slug, :string, null: false
      add :tax_code_id, references(:tax_codes, type: :binary_id), null: false

      timestamps(type: :timestamptz)
    end

    create unique_index(:product_types, [:name], prefix: prefix)
    create unique_index(:product_types, [:slug], prefix: prefix)

    ## Taxonomies

    create table(:taxonomies, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :slug, :string, null: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create unique_index(:taxonomies, [:name], prefix: prefix)
    create unique_index(:taxonomies, [:slug], prefix: prefix)
    create constraint(:taxonomies, :position_gte_zero, check: "position >= 0", prefix: prefix)

    ## Taxons

    create table(:taxons, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :taxonomy_id, references(:taxonomies, type: :binary_id), null: false
      add :name, :string, null: false
      add :slug, :string, null: false
      add :position, :integer, null: false, default: 0
      add :parent_ids, {:array, :binary_id}, null: false, default: []

      timestamps(type: :timestamptz)
    end

    create unique_index(:taxons, [:id, :taxonomy_id], prefix: prefix)

    alter table(:taxons, prefix: prefix) do
      add :parent_id,
          references(:taxons,
            type: :binary_id,
            with: [taxonomy_id: :taxonomy_id],
            name: :taxons_parent_in_taxonomy
          )
    end

    create unique_index(:taxons, [:slug], prefix: prefix)

    create unique_index(:taxons, [:taxonomy_id, :parent_id, :name],
             nulls_distinct: false,
             prefix: prefix
           )

    create index(:taxons, [:parent_id, :position], prefix: prefix)
    create index(:taxons, [:parent_ids], using: :gin, prefix: prefix)

    create constraint(:taxons, :parent_cannot_be_self,
             check: "parent_id IS NULL OR parent_id != id",
             prefix: prefix
           )

    create constraint(:taxons, :taxon_cannot_be_own_ancestor,
             check: "NOT (id = ANY(parent_ids))",
             prefix: prefix
           )

    create constraint(:taxons, :position_gte_zero, check: "position >= 0", prefix: prefix)

    execute """
    ALTER TABLE #{quoted}.taxons
        ADD CONSTRAINT taxons_taxonomy_id_parent_id_position_unique
        UNIQUE NULLS NOT DISTINCT (taxonomy_id, parent_id, position)
        DEFERRABLE INITIALLY DEFERRED
    """

    ## Products

    create table(:products, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :status, :string, null: false, default: "draft"
      add :physical_product, :boolean, null: false, default: true
      add :brand_id, references(:brands, type: :binary_id)
      add :product_type_id, references(:product_types, type: :binary_id), null: false
      add :primary_taxon_id, references(:taxons, type: :binary_id), null: false
      add :tax_code_id, references(:tax_codes, type: :binary_id)

      timestamps(type: :timestamptz)
    end

    create constraint(:products, :check_status,
             check: "status in ('draft', 'active', 'archived')",
             prefix: prefix
           )

    create unique_index(:products, [:slug], where: "status = 'active'", prefix: prefix)
    create index(:products, [:brand_id], prefix: prefix)
    create index(:products, [:product_type_id], prefix: prefix)
    create index(:products, [:primary_taxon_id], prefix: prefix)

    create unique_index(:products, [:id, :product_type_id],
             name: :products_id_product_type_id_unique,
             prefix: prefix
           )

    alter table(:products, prefix: prefix) do
      add :search_vector,
          :tsvector,
          generated: """
          ALWAYS AS (
            setweight(to_tsvector('english', coalesce(name, '')), 'A') ||
            setweight(to_tsvector('english', coalesce(description, '')), 'D')
          ) STORED
          """
    end

    execute "CREATE INDEX products_search_vector_gin ON #{quoted}.products USING gin (search_vector)"
    execute "CREATE INDEX products_name_trgm ON #{quoted}.products USING gin (name gin_trgm_ops)"

    ## Product Taxons

    create table(:product_taxons, primary_key: false, prefix: prefix) do
      add :product_id, references(:products, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :taxon_id, references(:taxons, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :position, :integer, null: false, default: 0
    end

    create index(:product_taxons, [:taxon_id], prefix: prefix)
    create index(:product_taxons, [:product_id, :position], prefix: prefix)
    create constraint(:product_taxons, :position_gte_zero, check: "position >= 0", prefix: prefix)

    execute """
    ALTER TABLE #{quoted}.products
      ADD CONSTRAINT products_primary_taxon_in_taxons
      FOREIGN KEY (id, primary_taxon_id)
      REFERENCES #{quoted}.product_taxons(product_id, taxon_id)
      DEFERRABLE INITIALLY DEFERRED
    """

    ## Product Options

    create table(:product_options, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :product_id,
          references(:products, type: :binary_id, on_delete: :delete_all),
          null: false

      add :name, :citext, null: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create unique_index(:product_options, [:product_id, :name], prefix: prefix)
    create index(:product_options, [:product_id, :position], prefix: prefix)

    create constraint(:product_options, :position_gte_zero,
             check: "position >= 0",
             prefix: prefix
           )

    create table(:product_option_values, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :product_option_id,
          references(:product_options, type: :binary_id, on_delete: :delete_all),
          null: false

      add :name, :citext, null: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create unique_index(:product_option_values, [:product_option_id, :name], prefix: prefix)

    create unique_index(:product_option_values, [:product_option_id, :id],
             name: :product_option_values_option_id_id_unique,
             prefix: prefix
           )

    create index(:product_option_values, [:product_option_id, :position], prefix: prefix)

    create constraint(:product_option_values, :position_gte_zero,
             check: "position >= 0",
             prefix: prefix
           )

    ## Property Definitions

    create table(:property_groups, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :slug, :string, null: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create unique_index(:property_groups, [:slug], prefix: prefix)

    create constraint(:property_groups, :position_gte_zero,
             check: "position >= 0",
             prefix: prefix
           )

    create table(:property_value_sets, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :slug, :string, null: false

      timestamps(type: :timestamptz)
    end

    create unique_index(:property_value_sets, [:name], prefix: prefix)
    create unique_index(:property_value_sets, [:slug], prefix: prefix)

    create table(:properties, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :property_group_id, references(:property_groups, type: :binary_id), null: false

      add :property_value_set_id,
          references(:property_value_sets, type: :binary_id, on_delete: :nilify_all)

      add :name, :string, null: false
      add :slug, :string, null: false
      add :value_type, :string, null: false
      add :unit, :string
      add :applies_to, :string, null: false
      add :filterable, :boolean, null: false, default: false
      add :multi_value, :boolean, null: false, default: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create unique_index(:properties, [:slug], prefix: prefix)
    create index(:properties, [:property_group_id, :position], prefix: prefix)
    create index(:properties, [:property_value_set_id], prefix: prefix)
    create constraint(:properties, :position_gte_zero, check: "position >= 0", prefix: prefix)

    create constraint(:properties, :check_value_type,
             check: "value_type in ('string', 'text', 'integer', 'decimal', 'boolean', 'date')",
             prefix: prefix
           )

    create constraint(:properties, :check_applies_to,
             check: "applies_to in ('product', 'variant')",
             prefix: prefix
           )

    create table(:property_options, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :property_value_set_id,
          references(:property_value_sets, type: :binary_id, on_delete: :delete_all), null: false

      add :name, :string, null: false
      add :slug, :string, null: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create unique_index(:property_options, [:property_value_set_id, :name], prefix: prefix)
    create unique_index(:property_options, [:property_value_set_id, :slug], prefix: prefix)
    create index(:property_options, [:property_value_set_id, :position], prefix: prefix)

    create constraint(:property_options, :position_gte_zero,
             check: "position >= 0",
             prefix: prefix
           )

    create table(:product_type_properties, primary_key: false, prefix: prefix) do
      add :product_type_id, references(:product_types, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :property_id, references(:properties, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :required, :boolean, null: false, default: false
      add :position, :integer, null: false, default: 0
    end

    create index(:product_type_properties, [:product_type_id, :position], prefix: prefix)

    create constraint(:product_type_properties, :position_gte_zero,
             check: "position >= 0",
             prefix: prefix
           )

    ## Variants

    create table(:variants, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :product_id,
          references(:products, type: :binary_id, on_delete: :delete_all),
          null: false

      add :sku, :string
      add :price, :money_with_currency, null: false
      add :quantity_available, :integer, default: 0, null: false
      add :enabled, :boolean, null: false, default: false
      add :master, :boolean, null: false, default: false
      add :inventory_policy, :string, null: false, default: "not_tracked"
      add :tax_code_id, references(:tax_codes, type: :binary_id)

      timestamps(type: :timestamptz)
    end

    create index(:variants, [:product_id], prefix: prefix)
    create index(:variants, [:product_id, :enabled], prefix: prefix)

    create unique_index(:variants, [:product_id],
             where: "master",
             name: :variants_one_master_per_product,
             prefix: prefix
           )

    create unique_index(:variants, [:sku], where: "sku IS NOT NULL", prefix: prefix)

    execute """
    CREATE INDEX variants_sku_search_trgm
    ON #{quoted}.variants USING gin ((lower(regexp_replace(sku, '[-[:space:]]+', '', 'g'))) gin_trgm_ops)
    WHERE sku IS NOT NULL
    """

    create constraint(:variants, :price_gte_zero, check: "(price).amount >= 0", prefix: prefix)

    create constraint(:variants, :quantity_available_gte_zero,
             check: "quantity_available >= 0",
             prefix: prefix
           )

    create constraint(:variants, :inventory_policy_allowed,
             check: "inventory_policy IN ('not_tracked', 'track_strict', 'track_allow')",
             prefix: prefix
           )

    create table(:variants_option_values, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :variant_id,
          references(:variants, type: :binary_id, on_delete: :delete_all),
          null: false

      add :product_option_id, :binary_id, null: false
      add :product_option_value_id, :binary_id, null: false
    end

    create index(:variants_option_values, [:variant_id], prefix: prefix)
    create index(:variants_option_values, [:product_option_id], prefix: prefix)
    create index(:variants_option_values, [:product_option_value_id], prefix: prefix)

    create unique_index(:variants_option_values, [:variant_id, :product_option_id],
             name: :variants_option_values_one_per_option,
             prefix: prefix
           )

    execute """
    ALTER TABLE #{quoted}.variants_option_values
      ADD CONSTRAINT variants_option_values_product_option_fkey
      FOREIGN KEY (product_option_id)
      REFERENCES #{quoted}.product_options(id)
      ON DELETE CASCADE
      DEFERRABLE INITIALLY DEFERRED
    """

    execute """
    ALTER TABLE #{quoted}.variants_option_values
      ADD CONSTRAINT variants_option_values_option_match
      FOREIGN KEY (product_option_id, product_option_value_id)
      REFERENCES #{quoted}.product_option_values(product_option_id, id)
      ON DELETE CASCADE
      DEFERRABLE INITIALLY DEFERRED
    """

    ## Property Values

    create table(:product_property_values, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :product_id, references(:products, type: :binary_id, on_delete: :delete_all),
        null: false

      add :property_id, references(:properties, type: :binary_id), null: false
      add :property_option_id, references(:property_options, type: :binary_id)
      add :string_value, :string
      add :text_value, :text
      add :integer_value, :integer
      add :decimal_value, :decimal
      add :boolean_value, :boolean
      add :date_value, :date

      timestamps(type: :timestamptz)
    end

    create index(:product_property_values, [:product_id], prefix: prefix)
    create index(:product_property_values, [:property_id], prefix: prefix)

    create unique_index(:product_property_values, [:product_id, :property_id],
             where: "property_option_id IS NULL",
             name: :product_property_values_single_unique,
             prefix: prefix
           )

    create unique_index(
             :product_property_values,
             [:product_id, :property_id, :property_option_id],
             where: "property_option_id IS NOT NULL",
             name: :product_property_values_multi_unique,
             prefix: prefix
           )

    create index(:product_property_values, [:property_id, :string_value], prefix: prefix)
    create index(:product_property_values, [:property_id, :integer_value], prefix: prefix)
    create index(:product_property_values, [:property_id, :decimal_value], prefix: prefix)
    create index(:product_property_values, [:property_id, :boolean_value], prefix: prefix)
    create index(:product_property_values, [:property_id, :date_value], prefix: prefix)
    create index(:product_property_values, [:property_id, :property_option_id], prefix: prefix)

    create table(:variant_property_values, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :variant_id, references(:variants, type: :binary_id, on_delete: :delete_all),
        null: false

      add :property_id, references(:properties, type: :binary_id), null: false
      add :property_option_id, references(:property_options, type: :binary_id)
      add :string_value, :string
      add :text_value, :text
      add :integer_value, :integer
      add :decimal_value, :decimal
      add :boolean_value, :boolean
      add :date_value, :date

      timestamps(type: :timestamptz)
    end

    create index(:variant_property_values, [:variant_id], prefix: prefix)
    create index(:variant_property_values, [:property_id], prefix: prefix)

    create unique_index(:variant_property_values, [:variant_id, :property_id],
             where: "property_option_id IS NULL",
             name: :variant_property_values_single_unique,
             prefix: prefix
           )

    create unique_index(
             :variant_property_values,
             [:variant_id, :property_id, :property_option_id],
             where: "property_option_id IS NOT NULL",
             name: :variant_property_values_multi_unique,
             prefix: prefix
           )

    create index(:variant_property_values, [:property_id, :property_option_id], prefix: prefix)
    create index(:variant_property_values, [:property_id, :integer_value], prefix: prefix)
    create index(:variant_property_values, [:property_id, :decimal_value], prefix: prefix)
    create index(:variant_property_values, [:property_id, :date_value], prefix: prefix)

    ## Variant shape validation

    create table(:product_variant_shape_validation_queue, primary_key: false, prefix: prefix) do
      add :product_id, :binary_id, primary_key: true
    end

    execute """
    CREATE FUNCTION #{quoted}.validate_product_variant_option_shape_for_product(p_product_id uuid)
    RETURNS void
    LANGUAGE plpgsql
    SET search_path = #{quoted}
    AS $$
    DECLARE
      invalid_variant_id uuid;
      duplicate_variant_id uuid;
      invalid_product_option_id uuid;
      product_status text;
      product_option_count integer;
      master_variant_id uuid;
    BEGIN
      IF p_product_id IS NULL THEN
        RETURN;
      END IF;

      SELECT p.status
      INTO product_status
      FROM products p
      WHERE p.id = p_product_id;

      IF NOT FOUND THEN
        RETURN;
      END IF;

      SELECT v.id
      INTO master_variant_id
      FROM variants v
      WHERE v.product_id = p_product_id
        AND v.master
      LIMIT 1;

      SELECT COUNT(*)
      INTO product_option_count
      FROM product_options po
      WHERE po.product_id = p_product_id;

      SELECT po.id
      INTO invalid_product_option_id
      FROM product_options po
      WHERE po.product_id = p_product_id
        AND NOT EXISTS (
          SELECT 1
          FROM product_option_values pov
          WHERE pov.product_option_id = po.id
        )
      LIMIT 1;

      IF invalid_product_option_id IS NOT NULL THEN
        RAISE EXCEPTION 'product option % has no values for product %', invalid_product_option_id, p_product_id
          USING ERRCODE = 'check_violation', CONSTRAINT = 'product_options_must_have_values';
      END IF;

      IF master_variant_id IS NULL THEN
        RAISE EXCEPTION 'product % must have a master variant', p_product_id
          USING ERRCODE = 'check_violation', CONSTRAINT = 'products_must_have_master_variant';
      END IF;

      SELECT v.id
      INTO invalid_variant_id
      FROM variants v
      WHERE v.product_id = p_product_id
        AND EXISTS (
          SELECT 1
          FROM variants_option_values vov
          JOIN product_options po ON po.id = vov.product_option_id
          WHERE vov.variant_id = v.id
            AND po.product_id != p_product_id
        )
      LIMIT 1;

      IF invalid_variant_id IS NOT NULL THEN
        RAISE EXCEPTION 'variant % uses an option not configured for product %', invalid_variant_id, p_product_id
          USING ERRCODE = 'check_violation', CONSTRAINT = 'variants_match_product_options';
      END IF;

      IF EXISTS (
        SELECT 1
        FROM variants_option_values vov
        WHERE vov.variant_id = master_variant_id
      ) THEN
        RAISE EXCEPTION 'master variant % must not have option values for product %', master_variant_id, p_product_id
          USING ERRCODE = 'check_violation', CONSTRAINT = 'master_variant_must_be_optionless';
      END IF;

      IF product_option_count = 0 THEN
        SELECT v.id
        INTO invalid_variant_id
        FROM variants v
        WHERE v.product_id = p_product_id
          AND NOT v.master
        LIMIT 1;

        IF invalid_variant_id IS NOT NULL THEN
          RAISE EXCEPTION 'simple product % cannot have non-master variants such as %', p_product_id, invalid_variant_id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'simple_products_only_allow_master_variant';
        END IF;
      ELSE
        SELECT v.id
        INTO invalid_variant_id
        FROM variants v
        WHERE v.product_id = p_product_id
          AND NOT v.master
          AND (
            SELECT COUNT(*)
            FROM variants_option_values vov
            WHERE vov.variant_id = v.id
          ) != product_option_count
        LIMIT 1;

        IF invalid_variant_id IS NOT NULL THEN
          RAISE EXCEPTION 'variant % does not cover all required product options for product %', invalid_variant_id, p_product_id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'variants_cover_all_product_options';
        END IF;

        WITH variant_option_sets AS (
          SELECT
            v.id,
            array_agg(
              vov.product_option_value_id
              ORDER BY vov.product_option_id
            ) AS option_value_ids
          FROM variants v
          JOIN variants_option_values vov ON vov.variant_id = v.id
          WHERE v.product_id = p_product_id
            AND NOT v.master
          GROUP BY v.id
        )
        SELECT variant_option_set.id
        INTO duplicate_variant_id
        FROM variant_option_sets variant_option_set
        WHERE EXISTS (
          SELECT 1
          FROM variant_option_sets other
          WHERE other.id != variant_option_set.id
            AND other.option_value_ids = variant_option_set.option_value_ids
        )
        LIMIT 1;

        IF duplicate_variant_id IS NOT NULL THEN
          RAISE EXCEPTION 'variant % duplicates another option combination for product %', duplicate_variant_id, p_product_id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'variants_unique_option_combination';
        END IF;

        IF EXISTS (
          SELECT 1
          FROM variants v
          WHERE v.product_id = p_product_id
            AND v.master
            AND v.enabled
        ) THEN
          RAISE EXCEPTION 'master variant % is not purchasable for optioned product %', master_variant_id, p_product_id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'optioned_products_master_variant_not_purchasable';
        END IF;
      END IF;

      IF product_status = 'active' THEN
        IF product_option_count = 0 THEN
          IF NOT EXISTS (
            SELECT 1
            FROM variants v
            WHERE v.product_id = p_product_id
              AND v.master
              AND v.enabled
          ) THEN
            RAISE EXCEPTION 'active simple product % must have an enabled master variant', p_product_id
              USING ERRCODE = 'check_violation', CONSTRAINT = 'active_products_must_have_purchasable_variant';
          END IF;
        ELSIF NOT EXISTS (
          SELECT 1
          FROM variants v
          WHERE v.product_id = p_product_id
            AND NOT v.master
            AND v.enabled
        ) THEN
          RAISE EXCEPTION 'active optioned product % must have an enabled non-master variant', p_product_id
            USING ERRCODE = 'check_violation', CONSTRAINT = 'active_products_must_have_purchasable_variant';
        END IF;
      END IF;
    END;
    $$
    """

    execute """
    CREATE FUNCTION #{quoted}.enqueue_product_variant_option_shape_validation()
    RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = #{quoted}
    AS $$
    DECLARE
      target_product_ids uuid[];
    BEGIN
      IF TG_TABLE_NAME = 'products' THEN
        target_product_ids := ARRAY[NEW.id, OLD.id];
      ELSIF TG_TABLE_NAME = 'variants' THEN
        target_product_ids := ARRAY[NEW.product_id, OLD.product_id];
      ELSIF TG_TABLE_NAME = 'variants_option_values' THEN
        SELECT array_agg(DISTINCT v.product_id)
        INTO target_product_ids
        FROM variants v
        WHERE v.id = ANY (ARRAY[NEW.variant_id, OLD.variant_id]);
      ELSIF TG_TABLE_NAME = 'product_option_values' THEN
        SELECT array_agg(DISTINCT po.product_id)
        INTO target_product_ids
        FROM product_options po
        WHERE po.id = ANY (ARRAY[NEW.product_option_id, OLD.product_option_id]);
      ELSE
        target_product_ids := ARRAY[NEW.product_id, OLD.product_id];
      END IF;

      INSERT INTO product_variant_shape_validation_queue (product_id)
      SELECT DISTINCT target.product_id
      FROM unnest(target_product_ids) AS target(product_id)
      WHERE target.product_id IS NOT NULL
      ON CONFLICT (product_id) DO NOTHING;

      RETURN NULL;
    END;
    $$
    """

    execute """
    CREATE FUNCTION #{quoted}.validate_queued_product_variant_option_shape()
    RETURNS trigger
    LANGUAGE plpgsql
    SET search_path = #{quoted}
    AS $$
    BEGIN
      PERFORM validate_product_variant_option_shape_for_product(NEW.product_id);

      DELETE FROM product_variant_shape_validation_queue
      WHERE product_id = NEW.product_id;

      RETURN NULL;
    END;
    $$
    """

    execute """
    CREATE CONSTRAINT TRIGGER product_variant_shape_validation_check
    AFTER INSERT ON #{quoted}.product_variant_shape_validation_queue
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION #{quoted}.validate_queued_product_variant_option_shape()
    """

    execute """
    CREATE TRIGGER product_options_variant_shape_enqueue
    AFTER INSERT OR UPDATE OF product_id OR DELETE ON #{quoted}.product_options
    FOR EACH ROW EXECUTE FUNCTION #{quoted}.enqueue_product_variant_option_shape_validation()
    """

    execute """
    CREATE TRIGGER product_option_values_variant_shape_enqueue
    AFTER INSERT OR UPDATE OF product_option_id OR DELETE ON #{quoted}.product_option_values
    FOR EACH ROW EXECUTE FUNCTION #{quoted}.enqueue_product_variant_option_shape_validation()
    """

    execute """
    CREATE TRIGGER variants_option_values_variant_shape_enqueue
    AFTER INSERT OR UPDATE OF variant_id, product_option_id, product_option_value_id OR DELETE ON #{quoted}.variants_option_values
    FOR EACH ROW EXECUTE FUNCTION #{quoted}.enqueue_product_variant_option_shape_validation()
    """

    execute """
    CREATE TRIGGER variants_variant_shape_enqueue
    AFTER INSERT OR UPDATE OF product_id, enabled, master OR DELETE ON #{quoted}.variants
    FOR EACH ROW EXECUTE FUNCTION #{quoted}.enqueue_product_variant_option_shape_validation()
    """

    execute """
    CREATE TRIGGER products_variant_shape_enqueue
    AFTER INSERT OR UPDATE OF status ON #{quoted}.products
    FOR EACH ROW EXECUTE FUNCTION #{quoted}.enqueue_product_variant_option_shape_validation()
    """

    ## Product Images

    create table(:product_images, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :status, :string, null: false, default: "pending"
      add :file_name, :string, null: false
      add :file_size, :integer, null: false
      add :file_type, :string, null: false
      add :alt_text, :string
      add :image_path, :string, null: false
      add :temp_upload_path, :string

      add :product_id,
          references(:products, type: :binary_id, on_delete: :delete_all),
          null: false

      add :position, :integer, null: false, default: 0

      timestamps(type: :timestamptz)
    end

    create constraint(:product_images, :check_status,
             check: "status IN ('pending', 'ready')",
             prefix: prefix
           )

    create constraint(:product_images, :check_temp_upload_path,
             check: "temp_upload_path IS NOT NULL OR status = 'ready'",
             prefix: prefix
           )

    create index(:product_images, [:product_id], prefix: prefix)
    create index(:product_images, [:product_id, :position], prefix: prefix)

    create constraint(:product_images, :position_gte_zero, check: "position >= 0", prefix: prefix)

    execute """
    ALTER TABLE #{quoted}.product_images
        ADD CONSTRAINT product_images_product_id_position_unique UNIQUE (product_id, position) DEFERRABLE INITIALLY DEFERRED
    """

    ## Users

    create table(:users, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :email, :citext, null: false
      add :hashed_password, :string
      add :confirmed_at, :timestamptz

      timestamps(type: :timestamptz)
    end

    create unique_index(:users, [:email], prefix: prefix)

    ## Tokens

    create table(:users_tokens, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :token, :binary, null: false
      add :context, :string, null: false
      add :sent_to, :string
      add :authenticated_at, :timestamptz

      timestamps(type: :timestamptz, updated_at: false)
    end

    create index(:users_tokens, [:user_id], prefix: prefix)
    create unique_index(:users_tokens, [:context, :token], prefix: prefix)

    ## Roles

    create table(:users_roles, primary_key: false, prefix: prefix) do
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :role, :string, primary_key: true

      timestamps(type: :timestamptz, updated_at: false)
    end

    create constraint(:users_roles, :check_role, check: "role = 'admin'", prefix: prefix)

    ## Customers

    create table(:customers, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :first_name, :string
      add :last_name, :string
      add :company_name, :string
      add :email, :citext, null: false
      add :phone, :citext
      add :status, :string, default: "active"
      add :default_shipping_address_id, :binary_id
      add :default_billing_address_id, :binary_id
      add :user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :deleted_at, :timestamptz

      timestamps(type: :timestamptz)
    end

    create constraint(:customers, :check_status,
             check: "status in ('active', 'blocked')",
             prefix: prefix
           )

    create unique_index(:customers, [:user_id], where: "user_id IS NOT NULL", prefix: prefix)

    ## Addresses

    create table(:addresses, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :customer_id, references(:customers, type: :binary_id, on_delete: :delete_all),
        null: false

      add :first_name, :string
      add :last_name, :string
      add :line1, :string
      add :line2, :string
      add :city, :string
      add :region, :string
      add :postal_code, :string
      add :country, :string, null: false
      add :phone, :string, null: false

      timestamps(type: :timestamptz)
    end

    create index(:addresses, [:customer_id], prefix: prefix)

    alter table(:customers, prefix: prefix) do
      modify :default_shipping_address_id,
             references(:addresses, type: :binary_id, on_delete: :nilify_all)

      modify :default_billing_address_id,
             references(:addresses, type: :binary_id, on_delete: :nilify_all)
    end

    ## Delivery methods

    create table(:delivery_methods, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :name, :string, null: false
      add :price, :money_with_currency, null: false
      add :fulfillment_type, :string, null: false

      timestamps(type: :timestamptz)
    end

    create unique_index(:delivery_methods, [:name], prefix: prefix)

    create constraint(:delivery_methods, :price_gte_zero,
             check: "(price).amount >= 0",
             prefix: prefix
           )

    create constraint(:delivery_methods, :check_fulfillment_type,
             check: "fulfillment_type in ('ship', 'pickup')",
             prefix: prefix
           )

    ## Orders

    create table(:orders, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :status, :string, null: false, default: "draft"
      add :lock_version, :integer, null: false, default: 1
      add :number, :string, null: false
      add :customer_id, references(:customers, type: :binary_id)
      add :email, :string

      add :billing_address_id, references(:addresses, type: :binary_id, on_delete: :nilify_all)
      add :shipping_address_id, references(:addresses, type: :binary_id, on_delete: :nilify_all)

      add :delivery_method_id,
          references(:delivery_methods, type: :binary_id, on_delete: :nilify_all)

      add :address_name, :string
      add :address_line1, :string
      add :address_line2, :string
      add :address_city, :string
      add :address_region, :string
      add :address_postal_code, :string
      add :address_country, :string
      add :address_phone, :string

      add :delivery_method_name, :string

      add :subtotal, :money_with_currency, null: false
      add :tax, :money_with_currency, null: false
      add :shipping_price, :money_with_currency, null: false

      add :total_price, :money_with_currency,
        generated:
          "ALWAYS AS (ROW((subtotal).currency_code, (subtotal).amount + (tax).amount + (shipping_price).amount)::money_with_currency) STORED",
        null: false

      add :notes, :text

      timestamps(type: :timestamptz)
    end

    create index(:orders, [:customer_id], prefix: prefix)
    create unique_index(:orders, [:number], prefix: prefix)

    create constraint(:orders, :check_status,
             check: "status in ('draft', 'pending', 'paid', 'shipped', 'delivered', 'canceled')",
             prefix: prefix
           )

    create constraint(:orders, :subtotal_gte_zero,
             check: "(subtotal).amount >= 0",
             prefix: prefix
           )

    create constraint(:orders, :tax_gte_zero, check: "(tax).amount >= 0", prefix: prefix)

    create constraint(:orders, :shipping_price_gte_zero,
             check: "(shipping_price).amount >= 0",
             prefix: prefix
           )

    create constraint(:orders, :totals_same_currency,
             check:
               "(subtotal).currency_code = (tax).currency_code AND (subtotal).currency_code = (shipping_price).currency_code",
             prefix: prefix
           )

    ## Order Items

    create table(:order_items, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :order_id, references(:orders, type: :binary_id, on_delete: :delete_all), null: false
      add :variant_id, references(:variants, type: :binary_id), null: false
      add :quantity, :integer, null: false
      add :price, :money_with_currency, null: false

      timestamps(type: :timestamptz)
    end

    create index(:order_items, [:order_id], prefix: prefix)
    create index(:order_items, [:variant_id], prefix: prefix)
    create unique_index(:order_items, [:order_id, :variant_id], prefix: prefix)
    create constraint(:order_items, :quantity_gte_zero, check: "quantity > 0", prefix: prefix)
    create constraint(:order_items, :price_gte_zero, check: "(price).amount >= 0", prefix: prefix)

    ## Carts

    create table(:carts, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :customer_id, references(:customers, type: :binary_id, on_delete: :delete_all)
      add :session_token, :string
      add :status, :string, null: false, default: "active"
      add :lock_version, :integer, null: false, default: 1
      add :last_touched_at, :timestamptz
      add :expires_at, :timestamptz, null: false

      timestamps(type: :timestamptz)
    end

    create unique_index(:carts, [:customer_id],
             where: "customer_id IS NOT NULL AND status = 'active'",
             prefix: prefix
           )

    create unique_index(:carts, [:session_token],
             where: "session_token IS NOT NULL AND status = 'active'",
             prefix: prefix
           )

    create constraint(:carts, :customer_or_session_token,
             check: "customer_id IS NOT NULL OR session_token IS NOT NULL",
             prefix: prefix
           )

    create constraint(:carts, :carts_check_status,
             check: "status in ('active', 'checked_out', 'merged', 'expired')",
             prefix: prefix
           )

    alter table(:orders, prefix: prefix) do
      add :cart_id, references(:carts, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:orders, [:cart_id], prefix: prefix)

    ## Cart items

    create table(:cart_items, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :cart_id, references(:carts, type: :binary_id, on_delete: :delete_all), null: false

      add :variant_id, references(:variants, type: :binary_id, on_delete: :delete_all),
        null: false

      add :quantity, :integer, null: false

      timestamps(type: :timestamptz)
    end

    create index(:cart_items, [:variant_id], prefix: prefix)
    create unique_index(:cart_items, [:cart_id, :variant_id], prefix: prefix)
    create constraint(:cart_items, :quantity_gte_zero, check: "quantity > 0", prefix: prefix)

    ## Payment Profiles

    create table(:payment_profiles, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :provider, :string, null: false
      add :provider_ref, :string, null: false

      add :customer_id, references(:customers, type: :binary_id, on_delete: :delete_all),
        null: false

      timestamps(type: :timestamptz)
    end

    create unique_index(:payment_profiles, [:provider, :provider_ref], prefix: prefix)
    create unique_index(:payment_profiles, [:provider, :customer_id], prefix: prefix)

    ## Payment Methods

    create table(:payment_methods, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :payment_profile_id,
          references(:payment_profiles, type: :binary_id, on_delete: :delete_all),
          null: false

      add :provider_ref, :string, null: false
      add :type, :string, null: false
      add :default, :boolean, null: false, default: false
      add :details, :map, null: false, default: %{}
      add :deleted_at, :timestamptz

      timestamps(type: :timestamptz)
    end

    create unique_index(:payment_methods, [:provider_ref], prefix: prefix)

    create unique_index(:payment_methods, [:payment_profile_id, :default],
             where: "\"default\" = true",
             prefix: prefix
           )

    ## Payment Intents

    create table(:payment_intents, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")

      add :payment_profile_id,
          references(:payment_profiles, type: :binary_id, on_delete: :delete_all),
          null: false

      add :provider, :string, null: false
      add :provider_ref, :string, null: false
      add :status, :string, null: false
      add :amount, :integer, null: false
      add :currency, :string, null: false
      add :client_secret, :string, null: false
      add :metadata, :map, null: false, default: %{}

      timestamps(type: :timestamptz)
    end

    create unique_index(:payment_intents, [:provider, :provider_ref], prefix: prefix)
    create index(:payment_intents, [:payment_profile_id], prefix: prefix)

    ## Checkout sessions

    create table(:checkout_sessions, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :order_id, references(:orders, type: :binary_id, on_delete: :delete_all), null: false
      add :status, :string, null: false, default: "active"
      add :current_step, :string
      add :lock_version, :integer, null: false, default: 1
      add :last_touched_at, :timestamptz
      add :expires_at, :timestamptz, null: false

      # payments
      add :payment_intent_id,
          references(:payment_intents, type: :binary_id, on_delete: :nilify_all)

      timestamps(type: :timestamptz)
    end

    create unique_index(:checkout_sessions, [:order_id], prefix: prefix)
    create index(:checkout_sessions, [:expires_at], prefix: prefix)

    create constraint(:checkout_sessions, :check_status,
             check: "status in ('active', 'abandoned', 'completed', 'expired')",
             prefix: prefix
           )

    create constraint(:checkout_sessions, :check_current_step,
             check:
               "current_step IS NULL OR current_step in ('contact', 'shipping', 'delivery', 'payment', 'review')",
             prefix: prefix
           )

    ## Tax Calculations

    create table(:tax_calculations, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :provider_ref, :string, null: false
      add :order_id, references(:orders, type: :binary_id, on_delete: :delete_all), null: false
      add :amount, :integer, null: false
      add :hash, :string, null: false

      timestamps(type: :timestamptz)
    end

    create unique_index(:tax_calculations, [:provider_ref], prefix: prefix)
    create unique_index(:tax_calculations, [:order_id, :hash], prefix: prefix)

    ## Tax Calculation Line Items

    create table(:tax_calculation_line_items, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :provider_ref, :string, null: false

      add :order_item_id,
          references(:order_items, type: :binary_id, on_delete: :delete_all),
          null: false

      add :calculation_id,
          references(:tax_calculations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :amount, :integer, null: false
    end

    create unique_index(:tax_calculation_line_items, [:provider_ref], prefix: prefix)

    ## Tax transactions

    create table(:tax_transaction_line_items, primary_key: false, prefix: prefix) do
      add :id, :binary_id, primary_key: true, default: fragment("uuidv7()")
      add :provider_ref, :string, null: false

      add :order_item_id,
          references(:order_items, type: :binary_id, on_delete: :delete_all),
          null: false
    end

    create unique_index(:tax_transaction_line_items, [:order_item_id], prefix: prefix)
    create unique_index(:tax_transaction_line_items, [:provider_ref], prefix: prefix)

    ## Settings

    create table(:settings, primary_key: false, prefix: prefix) do
      add :id, :boolean, primary_key: true, default: true
      add :address_enabled, :boolean, null: false, default: true
      add :payments_enabled, :boolean, null: false, default: true
      add :delivery_enabled, :boolean, null: false, default: true
      add :tax_enabled, :boolean, null: false, default: true
    end

    create constraint(:settings, :singleton, check: "id", prefix: prefix)

    execute "INSERT INTO #{quoted}.settings (id) VALUES (true)"

    execute """
    CREATE TRIGGER harbor_settings_changed
    AFTER INSERT OR UPDATE ON #{quoted}.settings
    FOR EACH ROW
    EXECUTE FUNCTION triggered_change_notification('harbor_settings_changed')
    """
  end

  def down(%{prefix: prefix, quoted_prefix: quoted}) do
    drop_if_exists table(:tax_transaction_line_items, prefix: prefix)
    drop_if_exists table(:tax_calculation_line_items, prefix: prefix)
    drop_if_exists table(:tax_calculations, prefix: prefix)
    drop_if_exists table(:checkout_sessions, prefix: prefix)
    drop_if_exists table(:payment_intents, prefix: prefix)
    drop_if_exists table(:payment_methods, prefix: prefix)
    drop_if_exists table(:payment_profiles, prefix: prefix)
    drop_if_exists table(:cart_items, prefix: prefix)

    alter table(:orders, prefix: prefix) do
      remove :cart_id
    end

    drop_if_exists table(:carts, prefix: prefix)
    drop_if_exists table(:order_items, prefix: prefix)
    drop_if_exists table(:orders, prefix: prefix)
    drop_if_exists table(:delivery_methods, prefix: prefix)

    execute "ALTER TABLE #{quoted}.customers DROP CONSTRAINT IF EXISTS customers_default_shipping_address_id_fkey"

    execute "ALTER TABLE #{quoted}.customers DROP CONSTRAINT IF EXISTS customers_default_billing_address_id_fkey"

    drop_if_exists table(:addresses, prefix: prefix)
    drop_if_exists table(:customers, prefix: prefix)
    drop_if_exists table(:users_roles, prefix: prefix)
    drop_if_exists table(:users_tokens, prefix: prefix)
    drop_if_exists table(:users, prefix: prefix)

    execute "DROP TRIGGER IF EXISTS harbor_settings_changed ON #{quoted}.settings"
    drop_if_exists table(:settings, prefix: prefix)

    execute "DROP TRIGGER IF EXISTS products_variant_shape_enqueue ON #{quoted}.products"

    execute "DROP TRIGGER IF EXISTS variants_variant_shape_enqueue ON #{quoted}.variants"

    execute "DROP TRIGGER IF EXISTS variants_option_values_variant_shape_enqueue ON #{quoted}.variants_option_values"

    execute "DROP TRIGGER IF EXISTS product_option_values_variant_shape_enqueue ON #{quoted}.product_option_values"

    execute "DROP TRIGGER IF EXISTS product_options_variant_shape_enqueue ON #{quoted}.product_options"

    execute """
    DROP TRIGGER IF EXISTS product_variant_shape_validation_check
    ON #{quoted}.product_variant_shape_validation_queue
    """

    execute "DROP FUNCTION IF EXISTS #{quoted}.validate_queued_product_variant_option_shape()"
    execute "DROP FUNCTION IF EXISTS #{quoted}.enqueue_product_variant_option_shape_validation()"

    execute "DROP FUNCTION IF EXISTS #{quoted}.validate_product_variant_option_shape_for_product(uuid)"

    drop_if_exists table(:product_variant_shape_validation_queue, prefix: prefix)
    drop_if_exists table(:product_images, prefix: prefix)
    drop_if_exists table(:variant_property_values, prefix: prefix)
    drop_if_exists table(:product_property_values, prefix: prefix)
    drop_if_exists table(:variants_option_values, prefix: prefix)
    drop_if_exists table(:variants, prefix: prefix)
    drop_if_exists table(:product_option_values, prefix: prefix)
    drop_if_exists table(:product_options, prefix: prefix)
    drop_if_exists table(:product_type_properties, prefix: prefix)
    drop_if_exists table(:property_options, prefix: prefix)
    drop_if_exists table(:properties, prefix: prefix)
    drop_if_exists table(:property_value_sets, prefix: prefix)
    drop_if_exists table(:property_groups, prefix: prefix)
    execute "ALTER TABLE #{quoted}.products DROP CONSTRAINT products_primary_taxon_in_taxons"
    drop_if_exists table(:product_taxons, prefix: prefix)
    drop_if_exists table(:products, prefix: prefix)
    drop_if_exists table(:taxons, prefix: prefix)
    drop_if_exists table(:taxonomies, prefix: prefix)
    drop_if_exists table(:product_types, prefix: prefix)
    drop_if_exists table(:brands, prefix: prefix)
    drop_if_exists table(:tax_codes, prefix: prefix)

    execute(Money.DDL.drop_money_with_currency())
  end
end
