"""CLI operations shared by the desktop model finder and the terminal."""

import finder
import hub
import library

COMMANDS = (
    "find",
    "download",
    "adapters",
    "add-adapter",
    "use-adapter",
    "options",
    "optimize",
    "run",
    "configure",
    "open-client",
    "client",
)


def add_arguments(sub):
    search = sub.add_parser("find", help="Show models that fit this computer")
    search.add_argument("query", nargs="?", default="")
    search.add_argument("--source", choices=["catalog", "hub"], default="catalog")
    search.add_argument(
        "--larger",
        action="store_true",
        help="Include system RAM and supported tiered engines",
    )
    download = sub.add_parser("download", help="Fetch and verify a selected model")
    download.add_argument("model", nargs="?")
    adapters = sub.add_parser(
        "adapters", help="Find Hugging Face add-ons for this base model"
    )
    adapters.add_argument("model")
    adapters.add_argument("query", nargs="?", default="")
    add = sub.add_parser("add-adapter", help="Download and verify a compatible add-on")
    add.add_argument("model")
    for parser in [download, add]:
        parser.add_argument("--repo", required=parser is add)
        parser.add_argument("--file", required=parser is add)
        parser.add_argument("--revision", required=parser is add)
    choose = sub.add_parser("use-adapter")
    choose.add_argument("model")
    group = choose.add_mutually_exclusive_group(required=True)
    group.add_argument("adapter", nargs="?")
    group.add_argument("--none", action="store_true")
    for name in ("options", "optimize", "run", "configure", "open-client", "client"):
        parser = sub.add_parser(name)
        parser.add_argument("model")
        if name != "options":
            parser.add_argument(
                "--engine",
                default="auto",
                required=name in ("configure", "open-client", "client"),
            )
        if name in ("configure", "open-client", "client"):
            parser.add_argument("--client", required=True)
        if name == "client":
            parser.add_argument("--prompt", help="Single message for terminal chat")
        if name == "optimize":
            parser.add_argument("--context", type=int, default=2048)
            parser.add_argument("--timeout", type=int, default=120)
        if name == "run":
            parser.add_argument("--instance")


def adapter_choice(row):
    return dict(
        row,
        file=row["filename"],
        name=row["repo"].rsplit("/", 1)[-1] + " · " + row["filename"].rsplit("/", 1)[-1],
        bytes=row.get("total_bytes", row["size"]),
        base=row.get("base_model"),
        attached=bool(row.get("selected")),
    )


def options(model):
    import clients
    import recipes

    data = recipes.options(model)
    for e in data["engines"]:
        e["name"] = e.get("label", e["id"])
        e.setdefault("can_optimize", e.get("available", False))
        e.setdefault("can_run", e["optimized"])
    data["clients"] = clients.list_clients(model, data)
    data["adapters"] = [adapter_choice(r) for r in hub.adapters(model)]
    definition = library.model_by_id(model)
    data["adapters_supported"] = (
        "llama" in definition["harnesses"]
        and definition.get("format", "gguf") == "gguf"
    )
    return data


def run(args):
    action = args.action
    if action == "find":
        return finder.search(args.query, args.source, args.larger)
    if action == "download":
        if args.model and not any((args.repo, args.file, args.revision)):
            item = finder.catalog_row(library.model_by_id(args.model), library.assets())
        elif not args.model and all((args.repo, args.file, args.revision)):
            item = finder.hub_row(
                hub.describe(args.repo, args.file, "model", revision=args.revision)
            )
            # A retry can use registered files already present in this Vault.
            pins = library.assets()
            for model in library.catalog():
                weight = pins.get(model.get("model"), {})
                if (
                    weight.get("repo", "").casefold(),
                    weight.get("source"),
                    weight.get("revision"),
                ) == (args.repo.casefold(), args.file, args.revision):
                    item["missing"] = finder.catalog_row(model, pins)["missing"]
                    break
        else:
            raise ValueError(
                "Choose a local model ID or pass --repo, --file and --revision together."
            )
        if not item.get("downloadable", True):
            raise ValueError("This model needs locally prepared files.")
        check = finder.fit_row(item, finder.snapshot(), True)
        if not check["fits"]:
            raise ValueError(check["reason"])
        if args.model:
            return hub.download_catalog(args.model)
        return hub.download(args.repo, args.file, "model", revision=args.revision)
    if action == "adapters":
        return dict(
            results=[
                adapter_choice(row)
                for row in hub.search(args.query, "adapter", args.model)
            ]
        )
    if action == "add-adapter":
        return hub.download(
            args.repo, args.file, "adapter", args.model, revision=args.revision
        )
    if action == "use-adapter":
        return hub.select_adapter(args.model, None if args.none else args.adapter)
    if action == "options":
        return options(args.model)
    import recipes

    if action == "optimize":
        result = recipes.optimize(args.model, args.engine, args.context, args.timeout)
        result.setdefault("message", "Finished testing local settings.")
        return result
    if action == "run":
        return recipes.run(args.model, args.engine, instance=args.instance)
    import clients

    if action == "configure":
        return clients.configure(
            args.model, args.engine, args.client, options(args.model)
        )
    if action == "open-client":
        return clients.open_terminal(args.model, args.engine, args.client)
    return clients.connect(args.model, args.engine, args.client, args.prompt)
