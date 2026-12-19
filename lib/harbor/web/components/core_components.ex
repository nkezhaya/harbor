defmodule Harbor.Web.CoreComponents do
  @moduledoc """
  Provides core UI components.
  """
  use Phoenix.Component
  use Gettext, backend: Harbor.Web.Gettext

  alias Phoenix.LiveView.JS

  @doc """
  Renders flash notices.

  ## Examples

      <.flash kind={:info} flash={@flash} />
      <.flash kind={:info} phx-mounted={show("#flash")}>Welcome Back!</.flash>
  """
  attr :id, :string, doc: "the optional id of flash container"
  attr :flash, :map, default: %{}, doc: "the map of flash messages to display"
  attr :title, :string, default: nil
  attr :kind, :atom, values: [:info, :error], doc: "used for styling and flash lookup"
  attr :rest, :global, doc: "the arbitrary HTML attributes to add to the flash container"

  slot :inner_block, doc: "the optional inner block that renders the flash message"

  def flash(assigns) do
    assigns = assign_new(assigns, :id, fn -> "flash-#{assigns.kind}" end)

    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, @kind)}
      id={@id}
      role="alert"
      class="pointer-events-auto w-full max-w-sm translate-y-0 transform rounded-lg bg-white opacity-100 shadow-lg outline-1 outline-black/5 transition duration-300 ease-out sm:translate-x-0 dark:bg-gray-800 dark:-outline-offset-1 dark:outline-white/10 starting:translate-y-2 starting:opacity-0 starting:sm:translate-x-2 starting:sm:translate-y-0"
      {@rest}
    >
      <div class="p-4">
        <div class="flex items-start">
          <div class="shrink-0">
            <.icon name={flash_icon_name(@kind)} class={flash_icon_class(@kind)} />
          </div>
          <div class="ml-3 w-0 flex-1 pt-0.5">
            <p :if={@title} class="text-sm font-medium text-gray-900 dark:text-white">
              {@title}
            </p>
            <p class={["text-sm text-gray-500 dark:text-gray-400", @title && "mt-1"]}>
              {msg}
            </p>
          </div>
          <div class="ml-4 flex shrink-0">
            <button
              type="button"
              class="inline-flex rounded-md text-gray-400 transition hover:text-gray-500 focus:outline-2 focus:outline-offset-2 focus:outline-indigo-600 dark:hover:text-white dark:focus:outline-indigo-500 cursor-pointer"
              phx-click={dismiss_flash(@id, @kind)}
            >
              <span class="sr-only">{gettext("Close")}</span>
              <.icon name="hero-x-mark" class="size-5" />
            </button>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp flash_icon_name(:error), do: "hero-x-circle"
  defp flash_icon_name(_), do: "hero-check-circle"

  defp flash_icon_class(:error), do: "size-6 text-red-400"
  defp flash_icon_class(_), do: "size-6 text-green-400"

  defp dismiss_flash(id, kind) do
    JS.push("lv:clear-flash", value: %{key: kind})
    |> hide("##{id}")
  end

  @doc """
  Renders a button with navigation support.

  ## Examples

      <.button>Send!</.button>
      <.button phx-click="go" variant="primary">Send!</.button>
      <.button navigate="/">Home</.button>
  """
  attr :rest, :global,
    include: ~w(href navigate patch method download name value disabled class type)

  attr :variant, :string, values: ~w(primary link)
  attr :size, :string, values: ~w(sm base custom), default: "sm"
  attr :label, :boolean, doc: "Set to true to render the button as an HTML label"
  slot :inner_block, required: true

  def button(%{rest: rest} = assigns) do
    variants = %{
      "primary" =>
        "rounded-md bg-indigo-600 font-semibold text-white disabled:bg-gray-200 disabled:text-gray-500 shadow-xs transition hover:bg-indigo-500 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-indigo-600 dark:bg-indigo-500 dark:hover:bg-indigo-400 dark:focus-visible:outline-indigo-400",
      "link" => nil,
      nil =>
        "rounded-md bg-white font-semibold text-gray-900 shadow-xs ring-1 ring-inset ring-gray-300 transition hover:bg-gray-50 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-indigo-600 dark:bg-white/10 dark:text-white dark:ring-white/15 dark:hover:bg-white/20"
    }

    sizes = %{
      "sm" => "px-3 py-2 text-sm",
      "base" => "px-3 py-2 text-base",
      "custom" => nil
    }

    shared_class =
      "inline-flex justify-center items-center gap-2 cursor-pointer disabled:cursor-not-allowed"

    base_class = Map.fetch!(variants, assigns[:variant])
    size_class = Map.fetch!(sizes, assigns[:size])

    {extra_class, rest} = Map.pop(rest, :class)
    class = [shared_class, base_class, extra_class, size_class]
    assigns = assign(assigns, class: class, rest: rest)

    cond do
      rest[:href] || rest[:navigate] || rest[:patch] ->
        ~H"""
        <.link class={@class} {@rest}>
          {render_slot(@inner_block)}
        </.link>
        """

      assigns[:label] ->
        ~H"""
        <label class={@class} {@rest}>
          {render_slot(@inner_block)}
        </label>
        """

      true ->
        ~H"""
        <button class={@class} {@rest}>
          {render_slot(@inner_block)}
        </button>
        """
    end
  end

  @doc """
  Renders a card, with optional header and actions.

  ## Examples

      <.card title="My Card">
        <:title>Card Title</:title>

        <:action>
          <.button>Action</.button>
        </:action>

        <:body>Card body</:body>
      </.card>
  """
  slot :title
  slot :action
  slot :body
  attr :hide_body, :boolean, default: false

  def card(assigns) do
    ~H"""
    <div class="overflow-hidden bg-white shadow-sm sm:rounded-lg dark:bg-gray-800/50 dark:shadow-none dark:outline dark:-outline-offset-1 dark:outline-white/10">
      <div
        :if={@title != [] || @action != []}
        class="border-b border-gray-200 px-4 py-5 sm:px-6 dark:border-white/10"
      >
        <div class="-mt-2 -ml-4 flex flex-wrap items-center justify-between sm:flex-nowrap">
          <div class="mt-2 ml-4">
            <h3 class="text-base font-semibold text-gray-900 dark:text-white">
              {render_slot(@title)}
            </h3>
          </div>
          <div class="mt-2 ml-4 shrink-0">
            <div :for={action <- @action} class="contents">
              {render_slot(action)}
            </div>
          </div>
        </div>
      </div>

      <div :if={not @hide_body} class="px-4 py-5 sm:p-6 divide-y divide-gray-200">
        {render_slot(@body)}
      </div>
    </div>
    """
  end

  @doc """
  Renders an input with label and error messages.

  A `Phoenix.HTML.FormField` may be passed as argument,
  which is used to retrieve the input name, id, and values.
  Otherwise all attributes may be passed explicitly.

  ## Types

  This function accepts all HTML input types, considering that:

    * You may also set `type="select"` to render a `<select>` tag

    * `type="checkbox"` is used exclusively to render boolean values

    * For live file uploads, see `Phoenix.Component.live_file_input/1`

  See https://developer.mozilla.org/en-US/docs/Web/HTML/Element/input
  for more information. Unsupported types, such as hidden and radio,
  are best written directly in your templates.

  ## Examples

      <.input field={@form[:email]} type="email" />
      <.input name="my-input" errors={["oh no!"]} />
  """
  attr :id, :any, default: nil
  attr :name, :any
  attr :label, :string, default: nil
  attr :icon, :string, default: nil, doc: "a leading icon for single-line text inputs"
  attr :value, :any

  attr :type, :string,
    default: "text",
    values: ~w(checkbox color date datetime-local email file month number password
               search select tel text textarea time url week)

  attr :field, Phoenix.HTML.FormField,
    doc: "a form field struct retrieved from the form, for example: @form[:email]"

  attr :errors, :list, default: []
  attr :checked, :boolean, doc: "the checked flag for checkbox inputs"
  attr :prompt, :string, default: nil, doc: "the prompt for select inputs"
  attr :options, :list, doc: "the options to pass to Phoenix.HTML.Form.options_for_select/2"
  attr :multiple, :boolean, default: false, doc: "the multiple flag for select inputs"
  attr :class, :string, default: nil, doc: "the input class to use over defaults"
  attr :error_class, :string, default: nil, doc: "the input error class to use over defaults"

  attr :rest, :global,
    include: ~w(accept autocomplete capture cols disabled form list max maxlength min minlength
                multiple pattern placeholder readonly required rows size step)

  def input(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    errors = if Phoenix.Component.used_input?(field), do: field.errors, else: []

    assigns
    |> assign(field: nil, id: assigns.id || field.id)
    |> assign(:errors, Enum.map(errors, &translate_error(&1)))
    |> assign_new(:name, fn -> if assigns.multiple, do: field.name <> "[]", else: field.name end)
    |> assign_new(:value, fn -> field.value end)
    |> input()
  end

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assign_new(assigns, :checked, fn ->
        Phoenix.HTML.Form.normalize_value("checkbox", assigns[:value])
      end)

    ~H"""
    <div class="space-y-1.5">
      <input type="hidden" name={@name} value="false" disabled={@rest[:disabled]} />
      <div class="flex gap-3">
        <div class="flex h-6 shrink-0 items-center">
          <div class="group grid size-4 grid-cols-1">
            <input
              type="checkbox"
              id={@id}
              name={@name}
              value="true"
              checked={@checked}
              class={[
                @class || checkbox_input_base_class(),
                @errors != [] && (@error_class || checkbox_input_error_class())
              ]}
              {@rest}
            />
            <svg
              viewBox="0 0 14 14"
              fill="none"
              class="pointer-events-none col-start-1 row-start-1 size-3.5 self-center justify-self-center stroke-white group-has-disabled:stroke-gray-950/25 dark:group-has-disabled:stroke-white/25"
            >
              <path
                d="M3 8L6 11L11 3.5"
                stroke-width="2"
                stroke-linecap="round"
                stroke-linejoin="round"
                class="opacity-0 group-has-checked:opacity-100"
              />
            </svg>
          </div>
        </div>
        <div class="text-sm/6">
          <label :if={@label} for={@id} class="font-medium text-gray-900 dark:text-white">
            {@label}
          </label>
          <.error :for={msg <- @errors}>{msg}</.error>
        </div>
      </div>
    </div>
    """
  end

  def input(%{type: "select", multiple: true} = assigns) do
    ~H"""
    <div class="space-y-1.5">
      <label :if={@label} for={@id} class="block text-sm/6 font-medium text-gray-900 dark:text-white">
        {@label}
      </label>
      <input type="hidden" name={@name} value="" />
      <select
        id={@id}
        name={@name}
        class={[
          @class || select_input_base_class(),
          "min-h-32 pr-3",
          @errors != [] && (@error_class || select_input_error_class())
        ]}
        multiple
        {@rest}
      >
        {Phoenix.HTML.Form.options_for_select(@options, @value)}
      </select>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "select"} = assigns) do
    ~H"""
    <div class="space-y-1.5">
      <label :if={@label} for={@id} class="block text-sm/6 font-medium text-gray-900 dark:text-white">
        {@label}
      </label>
      <div class="grid grid-cols-1">
        <select
          id={@id}
          name={@name}
          class={[
            @class || select_input_base_class(),
            @errors != [] && (@error_class || select_input_error_class())
          ]}
          multiple={@multiple}
          {@rest}
        >
          <option :if={@prompt} value="">{@prompt}</option>
          {Phoenix.HTML.Form.options_for_select(@options, @value)}
        </select>
        <.icon
          name="hero-chevron-down"
          class="pointer-events-none col-start-1 row-start-1 mr-2 size-5 self-center justify-self-end text-gray-400 sm:size-4 dark:text-gray-500"
        />
      </div>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "textarea"} = assigns) do
    ~H"""
    <div class="space-y-1.5">
      <label :if={@label} for={@id} class="block text-sm/6 font-medium text-gray-900 dark:text-white">
        {@label}
      </label>
      <textarea
        id={@id}
        name={@name}
        class={[
          @class || textarea_input_base_class(),
          @errors != [] && (@error_class || textarea_input_error_class())
        ]}
        {@rest}
      >{Phoenix.HTML.Form.normalize_value("textarea", @value)}</textarea>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # All other inputs text, datetime-local, url, password, etc. are handled here...
  def input(assigns) do
    ~H"""
    <div class="space-y-1.5">
      <label :if={@label} for={@id} class="block text-sm/6 font-medium text-gray-900 dark:text-white">
        {@label}
      </label>
      <div class="grid grid-cols-1">
        <input
          type={@type}
          name={@name}
          id={@id}
          value={Phoenix.HTML.Form.normalize_value(@type, @value)}
          class={[
            @class || text_input_base_class(),
            @icon && "col-start-1 row-start-1 pl-10",
            @errors != [] && (@error_class || text_input_error_class())
          ]}
          {@rest}
        />
        <.icon
          :if={@icon}
          name={@icon}
          class="pointer-events-none col-start-1 row-start-1 ml-3 size-5 self-center text-gray-400 dark:text-gray-500"
        />
      </div>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # Helper used by inputs to generate form errors
  defp text_input_base_class do
    "block w-full rounded-md bg-white px-3 py-1.5 text-base text-gray-900 shadow-xs outline-1 -outline-offset-1 outline-gray-300 placeholder:text-gray-400 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-indigo-600 sm:text-sm/6 dark:bg-white/5 dark:text-white dark:outline-white/10 dark:placeholder:text-gray-500 dark:focus-visible:outline-indigo-500"
  end

  defp text_input_error_class do
    "text-red-900 outline-red-300 placeholder:text-red-300 focus-visible:outline-red-500 dark:text-red-300 dark:outline-red-500/50 dark:placeholder:text-red-400/70 dark:focus-visible:outline-red-400"
  end

  defp select_input_base_class do
    "col-start-1 row-start-1 w-full appearance-none rounded-md bg-white py-1.5 pr-8 pl-3 text-base text-gray-900 shadow-xs outline-1 -outline-offset-1 outline-gray-300 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-indigo-600 sm:text-sm/6 dark:bg-white/5 dark:text-white dark:outline-white/10 dark:focus-visible:outline-indigo-500"
  end

  defp select_input_error_class do
    "text-red-900 outline-red-300 focus-visible:outline-red-500 dark:text-red-300 dark:outline-red-500/50 dark:focus-visible:outline-red-400"
  end

  defp checkbox_input_base_class do
    "col-start-1 row-start-1 appearance-none rounded-sm border border-gray-300 bg-white checked:border-indigo-600 checked:bg-indigo-600 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-indigo-600 disabled:border-gray-300 disabled:bg-gray-100 disabled:checked:bg-gray-100 dark:border-white/10 dark:bg-white/5 dark:checked:border-indigo-500 dark:checked:bg-indigo-500 dark:focus-visible:outline-indigo-500 dark:disabled:border-white/5 dark:disabled:bg-white/10 dark:disabled:checked:bg-white/10 forced-colors:appearance-auto"
  end

  defp checkbox_input_error_class do
    "border-red-300 focus-visible:outline-red-500 dark:border-red-500/50 dark:focus-visible:outline-red-400"
  end

  defp textarea_input_base_class do
    "block w-full min-h-32 rounded-md bg-white px-3 py-2 text-base text-gray-900 shadow-xs outline-1 -outline-offset-1 outline-gray-300 placeholder:text-gray-400 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-indigo-600 sm:text-sm/6 dark:bg-white/5 dark:text-white dark:outline-white/10 dark:placeholder:text-gray-500 dark:focus-visible:outline-indigo-500"
  end

  defp textarea_input_error_class do
    text_input_error_class()
  end

  @doc """
  Renders an error message.
  """
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p class="flex items-center gap-2 text-sm text-red-600 dark:text-red-400">
      <.icon name="hero-exclamation-circle" class="size-4" />
      {render_slot(@inner_block)}
    </p>
    """
  end

  @doc """
  Renders a header with title.
  """
  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class="flex flex-col gap-4 pb-6 sm:flex-row sm:items-start sm:justify-between sm:gap-6 md:items-center">
      <div class="min-w-0 flex-1">
        <h1 class="text-2xl/7 font-semibold text-gray-900 sm:text-3xl sm:tracking-tight dark:text-white">
          {render_slot(@inner_block)}
        </h1>
        <p :if={@subtitle != []} class="mt-2 text-sm/6 text-gray-600 dark:text-gray-300">
          {render_slot(@subtitle)}
        </p>
      </div>
      <div :if={@actions != []} class="flex shrink-0 flex-wrap items-center gap-3 sm:flex-nowrap">
        <div :for={action <- @actions} class="contents">
          {render_slot(action)}
        </div>
      </div>
    </header>
    """
  end

  @doc """
  Renders a table with generic styling.

  ## Examples

      <.table id="users" rows={@users}>
        <:col :let={user} label="id">{user.id}</:col>
        <:col :let={user} label="username">{user.username}</:col>
      </.table>
  """
  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :row_id, :any, default: nil, doc: "the function for generating the row id"
  attr :row_click, :any, default: nil, doc: "the function for handling phx-click on each row"

  attr :row_item, :any,
    default: &Function.identity/1,
    doc: "the function for mapping each row before calling the :col and :action slots"

  slot :col, required: true do
    attr :label, :string
  end

  slot :action, doc: "the slot for showing user actions in the last table column"

  def table(assigns) do
    assigns =
      with %{rows: %Phoenix.LiveView.LiveStream{}} <- assigns do
        assign(assigns, row_id: assigns.row_id || fn {id, _item} -> id end)
      end

    ~H"""
    <div class="overflow-hidden rounded-xl border border-gray-200 bg-white shadow-sm dark:border-white/10 dark:bg-gray-900">
      <table class="min-w-full divide-y divide-gray-300 dark:divide-white/10">
        <thead class="bg-gray-50 dark:bg-white/5">
          <tr>
            <th
              :for={col <- @col}
              scope="col"
              class="px-4 py-3.5 text-left text-sm font-semibold text-gray-900 first:pl-6 dark:text-white"
            >
              {col[:label]}
            </th>
            <th
              :if={@action != []}
              scope="col"
              class="px-4 py-3.5 text-right text-sm font-semibold text-gray-900 last:pr-6 dark:text-white"
            >
              <span class="sr-only">{gettext("Actions")}</span>
            </th>
          </tr>
        </thead>
        <tbody
          id={@id}
          phx-update={is_struct(@rows, Phoenix.LiveView.LiveStream) && "stream"}
          class="divide-y divide-gray-200 dark:divide-white/10"
        >
          <tr
            :for={row <- @rows}
            id={@row_id && @row_id.(row)}
            phx-click={@row_click && @row_click.(row)}
            class={[
              "transition",
              @row_click && "cursor-pointer hover:bg-gray-50 dark:hover:bg-white/5"
            ]}
          >
            <td
              :for={col <- @col}
              class="whitespace-nowrap px-4 py-4 text-sm text-gray-600 first:pl-6 first:font-medium first:text-gray-900 dark:text-gray-300 dark:first:text-white"
            >
              {render_slot(col, @row_item.(row))}
            </td>
            <td
              :if={@action != []}
              class="whitespace-nowrap px-4 py-4 text-right text-sm font-semibold last:pr-6"
            >
              <div class="flex justify-end gap-3">
                <div :for={action <- @action} class="contents">
                  {render_slot(action, @row_item.(row))}
                </div>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @doc """
  Renders LiveView pagination controls when there is more than one page.
  `page_path` receives a page number and returns the path to patch to.
  """
  attr :id, :string, required: true
  attr :page, :integer, required: true
  attr :total_pages, :integer, required: true
  attr :page_path, {:fun, 1}, required: true

  def pagination(assigns) do
    ~H"""
    <nav
      :if={@total_pages > 1}
      id={@id}
      aria-label={gettext("Pagination")}
      class="mt-6 flex items-center justify-between gap-2"
    >
      <div class="flex-1">
        <.button
          id={"#{@id}-previous"}
          patch={if @page > 1, do: @page_path.(@page - 1)}
          disabled={@page == 1}
          class="disabled:opacity-50"
        >
          {gettext("Previous")}
        </.button>
      </div>

      <span class="text-center text-sm text-gray-600 sm:hidden dark:text-gray-300">
        {gettext("Page %{page} of %{total}", page: @page, total: @total_pages)}
      </span>
      <div class="hidden items-center gap-1.5 sm:flex">
        <span :for={item <- pagination_items(@page, @total_pages)}>
          <%= if item == :ellipsis do %>
            <span aria-hidden="true" class="px-1 text-gray-500 dark:text-gray-400">…</span>
          <% else %>
            <.button
              id={"#{@id}-page-#{item}"}
              patch={@page_path.(item)}
              variant={if item == @page, do: "primary"}
              aria-label={gettext("Page %{page}", page: item)}
              aria-current={if item == @page, do: "page"}
              class="min-w-9"
            >
              {item}
            </.button>
          <% end %>
        </span>
      </div>

      <div class="flex flex-1 justify-end">
        <.button
          id={"#{@id}-next"}
          patch={if @page < @total_pages, do: @page_path.(@page + 1)}
          disabled={@page == @total_pages}
          class="disabled:opacity-50"
        >
          {gettext("Next")}
        </.button>
      </div>
    </nav>
    """
  end

  defp pagination_items(_page, total) when total <= 7, do: 1..total
  defp pagination_items(page, total) when page <= 4, do: [1, 2, 3, 4, 5, :ellipsis, total]

  defp pagination_items(page, total) when page >= total - 3 do
    [1, :ellipsis | Enum.to_list((total - 4)..total)]
  end

  defp pagination_items(page, total) do
    [1, :ellipsis, page - 1, page, page + 1, :ellipsis, total]
  end

  @doc """
  Renders a data list.

  ## Examples

      <.list>
        <:item title="Title">{@post.title}</:item>
        <:item title="Views">{@post.views}</:item>
      </.list>
  """
  slot :item, required: true do
    attr :title, :string, required: true
  end

  def list(assigns) do
    ~H"""
    <div class="overflow-hidden rounded-xl border border-gray-200 bg-white shadow-sm dark:border-white/10 dark:bg-gray-900">
      <dl class="divide-y divide-gray-200 dark:divide-white/10">
        <div :for={item <- @item} class="grid gap-4 px-4 py-4 sm:grid-cols-3 sm:px-6 sm:py-5">
          <dt class="text-sm font-medium text-gray-600 dark:text-gray-400">{item.title}</dt>
          <dd class="text-sm text-gray-900 sm:col-span-2 dark:text-gray-100">{render_slot(item)}</dd>
        </div>
      </dl>
    </div>
    """
  end

  @doc """
  Renders a generic empty state panel with icon, header, and supporting text.

  ## Examples

      <.empty_state icon="hero-folder-open" action_label="New Project">
        <:header>No projects</:header>
        <:subheader>Get started by creating a new project.</:subheader>
      </.empty_state>
  """
  attr :icon, :string, required: true, doc: "the icon name to render with the empty state"
  slot :header
  slot :subheader

  attr :action_label, :string,
    required: true,
    doc: "call-to-action button label rendered under the text"

  attr :rest, :global, include: ~w(href navigate patch)

  def empty_state(assigns) do
    ~H"""
    <div class="text-center">
      <.icon name={@icon} class="mx-auto size-12 text-gray-400 dark:text-gray-500" />
      <h3 :if={@header != []} class="mt-2 text-sm font-semibold text-gray-900 dark:text-white">
        {render_slot(@header)}
      </h3>
      <p :if={@subheader != []} class="mt-1 text-sm text-gray-500 dark:text-gray-400">
        {render_slot(@subheader)}
      </p>
      <div class="mt-6">
        <.button variant="primary" {@rest}>
          <.icon name="hero-plus" class="-mx-0.5 size-5" />
          {@action_label}
        </.button>
      </div>
    </div>
    """
  end

  @doc """
  Renders a [Heroicon](https://heroicons.com).

  Heroicons come in three styles – outline, solid, and mini.
  By default, the outline style is used, but solid and mini may
  be applied by using the `-solid` and `-mini` suffix.

  You can customize the size and colors of the icons by setting
  width, height, and background color classes.

  Icons are extracted from the `deps/heroicons` directory and bundled within
  your compiled app.css by the plugin in `assets/vendor/heroicons.js`.

  ## Examples

      <.icon name="hero-x-mark" />
      <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
  """
  attr :name, :string, required: true
  attr :class, :string, default: "size-4"

  def icon(%{name: "grip-vertical"} = assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      aria-hidden="true"
      data-slot="icon"
      fill="none"
      class={@class}
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M15 18.75a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5zm0-6a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5zm0-6a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5zm-6 12a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5zm0-6a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5zm0-6a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5Z"
      >
      </path>
    </svg>
    """
  end

  def icon(%{name: "hero-" <> _} = assigns) do
    ~H"""
    <span class={[@name, @class]} />
    """
  end

  @doc """
  Renders a dropdown of links with optional icons, separators, and a header.

  Links use normal Tab navigation. Escape closes the dropdown and returns
  focus to its trigger.

  ## Examples

      <.dropdown id="order-actions" aria-label="Options for order R123">
        <:item navigate="/orders/123">View</:item>
        <:item href="/orders/123/invoice">Invoice</:item>
      </.dropdown>
  """
  attr :id, :string, required: true

  attr :menu_width, :string,
    default: "sm",
    values: ~w(sm md),
    doc: "sm is 10rem wide; md is at least 16rem wide"

  attr :icon, :string, default: "hero-ellipsis-vertical"
  attr :rest, :global

  slot :header

  slot :item, required: true do
    attr :id, :string
    attr :navigate, :string
    attr :href, :string
    attr :patch, :string
    attr :method, :string
    attr :icon, :string
    attr :separator, :boolean
  end

  def dropdown(assigns) do
    ~H"""
    <div id={"#{@id}-dropdown"} class="relative" phx-click-away={hide_dropdown(@id)}>
      <button
        id={"#{@id}-btn"}
        type="button"
        class="relative flex min-h-11 min-w-11 items-center justify-center rounded-lg p-2 text-zinc-500 transition hover:bg-zinc-950/5 hover:text-zinc-950 aria-expanded:bg-zinc-950/5 aria-expanded:text-zinc-950 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-blue-500 cursor-pointer"
        phx-click={toggle_dropdown(@id)}
        data-close={hide_dropdown(@id) |> JS.focus(to: "##{@id}-btn")}
        aria-expanded="false"
        aria-controls={@id}
        {@rest}
      >
        <.icon name={@icon} class="size-6" />
      </button>

      <div
        id={@id}
        role="group"
        aria-labelledby={"#{@id}-btn"}
        class={[
          "hidden absolute right-0 top-full z-50 mt-2 isolate max-w-[calc(100vw-2rem)] origin-top-right rounded-xl bg-white/75 p-1 shadow-lg ring-1 ring-zinc-950/10 backdrop-blur-xl outline outline-transparent focus:outline-hidden",
          @menu_width == "sm" && "w-40",
          @menu_width == "md" && "min-w-64"
        ]}
        phx-window-keydown={JS.exec("data-close", to: "##{@id}-btn[aria-expanded='true']")}
        phx-key="escape"
      >
        <div :if={@header != []} class="px-3.5 pb-2 pt-2.5 sm:px-3">
          {render_slot(@header)}
        </div>
        <div :for={{item, index} <- Enum.with_index(@item)}>
          <hr
            :if={item[:separator]}
            class="mx-3.5 my-1 h-px border-0 bg-zinc-950/5 sm:mx-3 forced-colors:bg-[CanvasText]"
          />
          <.link
            id={item[:id] || "#{@id}-item-#{index}"}
            navigate={item[:navigate]}
            href={item[:href]}
            patch={item[:patch]}
            method={item[:method] || "get"}
            class="group flex items-center gap-2.5 rounded-lg px-3.5 py-2.5 text-base/6 text-zinc-950 hover:bg-blue-500 hover:text-white focus:bg-blue-500 focus:text-white focus:outline-hidden sm:gap-2 sm:px-3 sm:py-1.5 sm:text-sm/6 forced-colors:focus:bg-[Highlight] forced-colors:focus:text-[HighlightText]"
            phx-click={hide_dropdown(@id)}
          >
            <.icon
              :if={item[:icon]}
              name={item[:icon]}
              class="size-5 shrink-0 text-zinc-500 group-hover:text-inherit group-focus:text-inherit sm:size-4"
            />
            {render_slot(item)}
          </.link>
        </div>
      </div>
    </div>
    """
  end

  defp toggle_dropdown(id) do
    btn = "##{id}-btn"

    JS.toggle(
      to: "##{id}",
      in: {"transition ease-out duration-100", "opacity-0 scale-95", "opacity-100 scale-100"},
      out: {"transition ease-in duration-75", "opacity-100 scale-100", "opacity-0 scale-95"}
    )
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: btn)
  end

  defp hide_dropdown(id) do
    btn = "##{id}-btn"

    JS.hide(
      to: "##{id}",
      transition:
        {"transition ease-in duration-75", "opacity-100 scale-100", "opacity-0 scale-95"}
    )
    |> JS.set_attribute({"aria-expanded", "false"}, to: btn)
  end

  ## JS Commands

  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: 300,
      transition:
        {"transition-all ease-out duration-300",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all ease-in duration-200", "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  @doc """
  Translates an error message using gettext.
  """
  def translate_error({msg, opts}) do
    # When using gettext, we typically pass the strings we want
    # to translate as a static argument:
    #
    #     # Translate the number of files with plural rules
    #     dngettext("errors", "1 file", "%{count} files", count)
    #
    # However the error messages in our forms and APIs are generated
    # dynamically, so we need to translate them by calling Gettext
    # with our gettext backend as first argument. Translations are
    # available in the errors.po file (as we use the "errors" domain).
    if count = opts[:count] do
      Gettext.dngettext(Harbor.Web.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(Harbor.Web.Gettext, "errors", msg, opts)
    end
  end

  @doc """
  Translates the errors for a field from a keyword list of errors.
  """
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end
end
