defmodule Harbor.Web.Admin.ProductLive.IndexTest do
  use Harbor.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Harbor.CatalogFixtures
  import Harbor.TaxonomiesFixtures

  alias Harbor.Catalog
  alias Harbor.Catalog.Product

  setup :register_and_log_in_admin

  setup do
    taxon = taxon_fixture()
    product_type = product_type_fixture()
    product = product_fixture(%{primary_taxon_id: taxon.id, product_type_id: product_type.id})
    [taxon: taxon, product_type: product_type, product: product]
  end

  test "lists products without pagination when there is only one page", %{
    conn: conn,
    product: product
  } do
    {:ok, index_live, _html} = live(conn, "/admin/products")

    assert has_element?(index_live, "h1", "Listing Products")
    assert has_element?(index_live, "#products-#{product.id}", product.name)
    refute has_element?(index_live, "#products-pagination")
  end

  test "searches as you type and accepts a SKU on submit", %{conn: conn, product: product} do
    draft = product_fixture(%{name: "Wool Blanket", status: :draft})
    {:ok, view, _html} = live(conn, "/admin/products")

    view |> form("#products-search-form", search: "  wool  ") |> render_change()

    assert_patch(view, "/admin/products?search=wool")
    assert has_element?(view, "#products-search[value=wool]")
    assert has_element?(view, "#products-#{draft.id}")
    refute has_element?(view, "#products-#{product.id}")

    sku = product.master_variant.sku
    view |> form("#products-search-form", search: sku) |> render_submit()

    assert_patch(view, "/admin/products?search=#{sku}")
    assert has_element?(view, "#products-#{product.id}")
    refute has_element?(view, "#products-#{draft.id}")
  end

  test "shows an unmatched URL search and restores the product list when cleared", %{
    conn: conn,
    product: product
  } do
    {:ok, view, _html} = live(conn, "/admin/products?search=unicorn")

    assert has_element?(view, "#products-search[value=unicorn]")
    assert has_element?(view, "#products-no-results", "No products match your search.")
    refute has_element?(view, "#products")

    view |> form("#products-search-form", search: "") |> render_change()

    assert_patch(view, "/admin/products")
    refute has_element?(view, "#products-no-results")
    assert has_element?(view, "#products-#{product.id}")
  end

  test "search resets the page, keeps listing options and persists across pages", %{conn: conn} do
    [first, second] =
      for name <- ~w(Beanie Scarf) do
        product_fixture(%{name: name, description: "Merino wool", status: :draft})
      end

    {:ok, view, _html} =
      live(conn, "/admin/products?page=2&per_page=1&sort=name_asc&status=draft")

    assert has_element?(view, "#products-#{second.id}")

    view |> form("#products-search-form", search: "merino") |> render_change()

    assert_patch(view, "/admin/products?per_page=1&search=merino&sort=name_asc&status=draft")
    assert has_element?(view, "#products-#{first.id}")

    view |> element("#products-pagination-next") |> render_click()

    assert_patch(
      view,
      "/admin/products?page=2&per_page=1&search=merino&sort=name_asc&status=draft"
    )

    assert has_element?(view, "#products-search[value=merino]")
    assert has_element?(view, "#products-#{second.id}")

    view |> form("#products-search-form", search: "merino") |> render_submit()
    refute_patched(view)

    view |> form("#products-search-form", search: "   ") |> render_change()

    assert_patch(view, "/admin/products?per_page=1&sort=name_asc&status=draft")
    assert has_element?(view, "#products-#{first.id}")
  end

  test "filters by status and restores all products when cleared", %{conn: conn, product: active} do
    draft = product_fixture(%{status: :draft})
    {:ok, view, _html} = live(conn, "/admin/products")

    view |> form("#products-search-form", status: "draft") |> render_change()

    assert_patch(view, "/admin/products?status=draft")
    assert has_element?(view, "#products-#{draft.id}")
    refute has_element?(view, "#products-#{active.id}")

    view |> form("#products-search-form", status: "") |> render_change()

    assert_patch(view, "/admin/products")
    assert has_element?(view, "#products-#{active.id}")
    assert has_element?(view, "#products-#{draft.id}")
  end

  test "sorts by name and price and returns to newest first", %{conn: conn} do
    [beanie, scarf] =
      for {name, price} <- [{"Beanie", 60}, {"Scarf", 25}] do
        product_fixture(%{
          name: name,
          status: :draft,
          master_variant: %{price: Money.new(:USD, price)}
        })
      end

    {:ok, view, _html} = live(conn, "/admin/products?status=draft")
    assert has_element?(view, "#products-sort option[value=newest][selected]")

    for {sort, first} <- [
          {"name_asc", beanie},
          {"name_desc", scarf},
          {"price_desc", beanie},
          {"price_asc", scarf}
        ] do
      view |> form("#products-search-form", sort: sort) |> render_change()

      assert_patch(view, "/admin/products?sort=#{sort}&status=draft")
      assert has_element?(view, "#products-sort option[value=#{sort}][selected]")
      assert has_element?(view, "#products-#{first.id}:first-child")
    end

    view |> form("#products-search-form", sort: "newest") |> render_change()

    assert_patch(view, "/admin/products?status=draft")
    assert has_element?(view, "#products-sort option[value=newest][selected]")
    assert has_element?(view, "#products-#{scarf.id}:first-child")
  end

  test "changing sort resets the page and breaks ties within search results", %{conn: conn} do
    best_match = product_fixture(%{name: "Wool Blanket"})
    beanie = product_fixture(%{name: "Beanie", description: "Merino wool"})
    scarf = product_fixture(%{name: "Scarf", description: "Merino wool"})

    {:ok, view, _html} =
      live(conn, "/admin/products?page=2&per_page=1&search=wool&sort=name_desc")

    assert has_element?(view, "#products-sort option[value=name_desc][selected]")
    assert has_element?(view, "#products-#{scarf.id}")

    view |> form("#products-search-form", sort: "name_asc") |> render_change()

    assert_patch(view, "/admin/products?per_page=1&search=wool&sort=name_asc")
    assert has_element?(view, "#products-search[value=wool]")
    assert has_element?(view, "#products-#{best_match.id}")

    view |> element("#products-pagination-next") |> render_click()

    assert_patch(view, "/admin/products?page=2&per_page=1&search=wool&sort=name_asc")
    assert has_element?(view, "#products-sort option[value=name_asc][selected]")
    assert has_element?(view, "#products-#{beanie.id}")
  end

  test "patches between pages while preserving filters, sort and page size", %{conn: conn} do
    [first, second] =
      for name <- ~w(Alpha Beta) do
        product_with_options_fixture([{"Color", ["Red", "Blue"]}], %{name: name, status: :draft})
      end

    params = %{
      "options" => %{"color" => "red"},
      "status" => "draft",
      "sort" => "name_asc",
      "per_page" => "1"
    }

    path = "/admin/products?#{Plug.Conn.Query.encode(params)}"
    {:ok, view, _html} = live(conn, path)

    assert has_element?(view, "#products-#{first.id}")
    refute has_element?(view, "#products-#{second.id}")
    assert has_element?(view, "#products-pagination-previous[disabled]")
    assert has_element?(view, "#products-pagination-page-1[aria-current=page]")

    view |> element("#products-pagination-next") |> render_click()

    assert %{path: "/admin/products", query: query} = URI.parse(assert_patch(view))
    assert Plug.Conn.Query.decode(query) == Map.put(params, "page", "2")
    refute has_element?(view, "#products-#{first.id}")
    assert has_element?(view, "#products-#{second.id}")
    assert has_element?(view, "#products-pagination-page-2[aria-current=page]")
    assert has_element?(view, "#products-pagination-next[disabled]")

    view |> element("#products-pagination-previous") |> render_click()

    assert_patch(view, path)
    assert has_element?(view, "#products-#{first.id}")
    refute has_element?(view, "#products-#{second.id}")
  end

  test "uses the clamped page and keeps long page lists compact", %{conn: conn} do
    for _ <- 1..8, do: product_fixture(%{status: :draft})
    {:ok, view, _html} = live(conn, "/admin/products?page=999&per_page=1")

    assert has_element?(view, "#products-pagination-page-9[aria-current=page]")
    assert has_element?(view, "#products-pagination-next[disabled]")
    refute has_element?(view, "#products-pagination-page-2")

    view |> element("#products-pagination-page-5") |> render_click()

    assert_patch(view, "/admin/products?page=5&per_page=1")
    assert has_element?(view, "#products-pagination-page-5[aria-current=page]")
    assert has_element?(view, "#products-pagination", "Page 5 of 9")
    assert has_element?(view, "#products-pagination-page-1")
    assert has_element?(view, "#products-pagination-page-9")
    refute has_element?(view, "#products-pagination-page-3")
    refute has_element?(view, "#products-pagination-page-7")
  end

  test "saves new product", %{conn: conn, taxon: taxon, product_type: product_type} do
    {:ok, index_live, _html} = live(conn, "/admin/products")

    assert {:ok, form_live, _} =
             index_live
             |> element("a", "New Product")
             |> render_click()
             |> follow_redirect(conn, "/admin/products/new")

    assert has_element?(form_live, "h1", "New Product")

    assert form_live
           |> form("#product-form", product: invalid_attrs())
           |> render_change() =~ "can&#39;t be blank"

    assert {:ok, index_live, _html} =
             form_live
             |> form("#product-form",
               product:
                 create_attrs(%{
                   primary_taxon_id: taxon.id,
                   product_type_id: product_type.id
                 })
             )
             |> render_submit()
             |> follow_redirect(conn, "/admin/products")

    assert has_element?(index_live, "[role=alert]", "Product created successfully")
    assert has_element?(index_live, "#products", "some name")
  end

  test "creates an active simple product", %{
    conn: conn,
    taxon: taxon,
    product_type: product_type
  } do
    {:ok, form_live, _html} = live(conn, "/admin/products/new")

    params =
      create_attrs(%{
        name: "Active simple product",
        status: :active,
        primary_taxon_id: taxon.id,
        product_type_id: product_type.id,
        master_variant: %{price: "25.00"}
      })

    assert {:ok, index_live, _html} =
             form_live
             |> form("#product-form", product: params)
             |> render_submit()
             |> follow_redirect(conn, "/admin/products")

    assert has_element?(index_live, "[role=alert]", "Product created successfully")

    product = Repo.get_by!(Product, name: "Active simple product")
    product = Catalog.get_product!(product.id)
    assert product.status == :active
    assert product.master_variant.enabled
  end

  test "updates product in listing", %{conn: conn, product: product} do
    {:ok, index_live, _html} = live(conn, "/admin/products")

    assert {:ok, form_live, _html} =
             index_live
             |> element("#products-#{product.id} a", "Edit")
             |> render_click()
             |> follow_redirect(conn, "/admin/products/#{product.id}/edit")

    assert has_element?(form_live, "h1", "Edit Product")

    assert form_live
           |> form("#product-form", product: invalid_attrs())
           |> render_change() =~ "can&#39;t be blank"

    assert {:ok, index_live, _html} =
             form_live
             |> form("#product-form", product: update_attrs())
             |> render_submit()
             |> follow_redirect(conn, "/admin/products")

    assert has_element?(index_live, "[role=alert]", "Product updated successfully")
    assert has_element?(index_live, "#products", "some updated name")
  end

  test "deletes product in listing", %{conn: conn, product: product} do
    {:ok, index_live, _html} = live(conn, "/admin/products")

    assert index_live |> element("#products-#{product.id} a", "Delete") |> render_click()
    refute has_element?(index_live, "#products-#{product.id}")
  end

  test "deletion stays on the filtered page until the last page disappears", %{conn: conn} do
    [first, second, third] =
      for name <- ~w(Alpha Beta Gamma), do: product_fixture(%{name: name, status: :draft})

    {:ok, view, _html} =
      live(conn, "/admin/products?page=2&per_page=1&sort=name_asc&status=draft")

    view |> element("#products-#{second.id} a", "Delete") |> render_click()

    assert has_element?(view, "#products-#{third.id}")
    refute has_element?(view, "#products-#{first.id}")
    assert has_element?(view, "#products-pagination-page-2[aria-current=page]")
    assert has_element?(view, "#products-pagination-next[disabled]")

    view |> element("#products-#{third.id} a", "Delete") |> render_click()

    assert_patch(view, "/admin/products?per_page=1&sort=name_asc&status=draft")
    assert has_element?(view, "#products-#{first.id}")
    refute has_element?(view, "#products-pagination")
  end

  test "saves a product with multiple taxons and product options", %{
    conn: conn,
    taxon: primary_taxon,
    product_type: product_type
  } do
    secondary_taxon = taxon_fixture()

    {:ok, index_live, _html} = live(conn, "/admin/products")

    assert {:ok, form_live, _} =
             index_live
             |> element("a", "New Product")
             |> render_click()
             |> follow_redirect(conn, "/admin/products/new")

    params = %{
      name: "Trail Shoe",
      status: :draft,
      description: "All-terrain running shoe.",
      primary_taxon_id: primary_taxon.id,
      taxon_ids: [primary_taxon.id, secondary_taxon.id],
      product_type_id: product_type.id,
      product_options_sort: ["0", "1"],
      product_options: %{
        "0" => %{
          "name" => "Size",
          "values_sort" => ["0", "1"],
          "values" => %{
            "0" => %{"name" => "8"},
            "1" => %{"name" => "9"}
          }
        },
        "1" => %{
          "name" => "Color",
          "values_sort" => ["0", "1"],
          "values" => %{
            "0" => %{"name" => "Black"},
            "1" => %{"name" => "White"}
          }
        }
      }
    }

    assert {:ok, _index_live, _html} =
             form_live
             |> element("#product-form")
             |> render_submit(%{"product" => params})
             |> follow_redirect(conn, "/admin/products")

    product = Repo.get_by!(Product, name: "Trail Shoe")
    product = Catalog.get_product!(product.id)

    assert Enum.map(product.product_taxons, & &1.taxon_id) == [
             primary_taxon.id,
             secondary_taxon.id
           ]

    assert Enum.map(product.product_options, & &1.name) == ["Size", "Color"]
    assert product.master_variant.master
    assert product.variants == []
  end

  defp create_attrs(attrs) do
    Enum.into(attrs, %{
      name: "some name",
      status: :draft,
      description: "some description"
    })
  end

  defp update_attrs do
    %{
      name: "some updated name",
      status: :active,
      description: "some updated description"
    }
  end

  defp invalid_attrs do
    %{name: nil, status: nil, description: nil}
  end
end
