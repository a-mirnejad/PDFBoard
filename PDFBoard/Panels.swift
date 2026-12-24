import UIKit

/// Saved documents, newest first.
final class LibraryViewController: UITableViewController {
    var onOpenPDF: (() -> Void)?
    var onNew: ((CGSize) -> Void)?
    var onPick: ((String) -> Void)?

    private let current: String
    private var documents: [Document] = Store.shared.all()

    init(current: String) {
        self.current = current
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    static func stamp(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Files"
        view.tintColor = Theme.ink
        tableView.backgroundColor = Theme.soft
        navigationController?.navigationBar.titleTextAttributes = [.font: Theme.font(17, .semibold), .foregroundColor: Theme.ink]
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        let sizes: [(String, CGSize)] = [
            ("16:9 for video", CGSize(width: 960, height: 540)),
            ("4:3 fills the iPad", CGSize(width: 960, height: 720)),
            ("A4 portrait", CGSize(width: 595, height: 842))
        ]
        let new = UIBarButtonItem(title: "New notebook", menu: UIMenu(children: sizes.map { item in
            UIAction(title: item.0) { [weak self] _ in self?.leave { $0.onNew?(item.1) } }
        }))
        let open = UIBarButtonItem(title: "Open PDF", primaryAction: UIAction(title: "Open PDF") { [weak self] _ in
            self?.leave { $0.onOpenPDF?() }
        })
        navigationItem.rightBarButtonItems = [open, new]
    }

    private func leave(_ then: @escaping (LibraryViewController) -> Void) {
        dismiss(animated: true) { then(self) }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { documents.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let document = documents[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = document.name
        content.textProperties.font = Theme.font(16)
        content.secondaryTextProperties.font = Theme.font(13, .regular)
        content.secondaryTextProperties.color = Theme.muted
        content.secondaryText = String(document.pages.count) + (document.pages.count == 1 ? " page, " : " pages, ") + LibraryViewController.stamp(document.modified)
        cell.contentConfiguration = content
        cell.accessoryType = document.id == current ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let document = documents[indexPath.row]
        leave { if document.id != $0.current { $0.onPick?(document.id) } }
    }

    override func tableView(_ tableView: UITableView,
                            trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let document = documents[indexPath.row]
        // The open document stays; open another one to delete it.
        guard document.id != current else { return nil }
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            self?.confirmDelete(document)
            done(false)
        }
        let configuration = UISwipeActionsConfiguration(actions: [delete])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    private func confirmDelete(_ document: Document) {
        let box = UIAlertController(title: "Delete “" + document.name + "”?", message: "Its pages and ink are removed for good.", preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            Store.shared.delete(document.id)
            self?.documents.removeAll { $0.id == document.id }
            self?.tableView.reloadData()
        })
        box.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(box, animated: true)
    }
}

/// Side panel with page pictures.
final class PagesViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onPick: ((Int) -> Void)?
    var onClose: (() -> Void)?
    var onAdd: ((PaperStyle) -> Void)?
    var onInsertPDF: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onMove: ((Int) -> Void)?
    var onDelete: (() -> Void)?

    private var document: Document?
    private var renderer: PageRenderer?
    private var selected = 0
    private lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bar
        view.tintColor = Theme.ink

        let add = UIButton(type: .system)
        add.setTitle("Add", for: .normal)
        add.titleLabel?.font = Theme.font(15)
        add.setImage(Theme.symbol("plus", 14), for: .normal)
        var items: [UIMenuElement] = PaperStyle.allCases.map { paper in
            UIAction(title: paper.title + " page") { [weak self] _ in self?.onAdd?(paper) }
        }
        items.append(UIAction(title: "Pages from a PDF…", image: UIImage(systemName: "doc")) { [weak self] _ in self?.onInsertPDF?() })
        add.menu = UIMenu(children: items)
        add.showsMenuAsPrimaryAction = true

        let row = UIStackView(arrangedSubviews: [
            add,
            button("plus.square.on.square", "Duplicate page") { [weak self] in self?.onDuplicate?() },
            button("arrow.up", "Move page earlier") { [weak self] in self?.onMove?(-1) },
            button("arrow.down", "Move page later") { [weak self] in self?.onMove?(1) },
            button("trash", "Delete page") { [weak self] in self?.onDelete?() },
            button("xmark", "Close") { [weak self] in self?.onClose?() }
        ])
        row.distribution = .fillProportionally
        grid.backgroundColor = .clear
        grid.dataSource = self
        grid.delegate = self
        grid.register(PageCell.self, forCellWithReuseIdentifier: "page")
        for v in [row, grid] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            row.heightAnchor.constraint(equalToConstant: 46),
            grid.topAnchor.constraint(equalTo: row.bottomAnchor),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(Theme.symbol(symbol, 15), for: .normal)
        button.accessibilityLabel = label
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    func reload(_ document: Document, _ renderer: PageRenderer) {
        self.document = document
        self.renderer = renderer
        selected = document.current
        grid.reloadData()
        grid.layoutIfNeeded()
        reveal()
    }

    func select(_ index: Int) {
        guard index != selected else { return }
        selected = index
        for path in grid.indexPathsForVisibleItems {
            (grid.cellForItem(at: path) as? PageCell)?.mark(path.item == selected)
        }
        reveal()
    }

    private func reveal() {
        guard selected < grid.numberOfItems(inSection: 0) else { return }
        grid.scrollToItem(at: IndexPath(item: selected, section: 0), at: .centeredVertically, animated: false)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        document?.pages.count ?? 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let made = collectionView.dequeueReusableCell(withReuseIdentifier: "page", for: indexPath)
        guard let cell = made as? PageCell, let page = document?.pages[indexPath.item] else { return made }
        cell.label.text = String(indexPath.item + 1)
        cell.picture.image = nil
        cell.pageID = page.id
        cell.mark(indexPath.item == selected)
        renderer?.thumbnail(page, pixelsWide: 260) { [weak cell] image in
            if cell?.pageID == page.id { cell?.picture.image = image }
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        guard let page = document?.pages[indexPath.item] else { return CGSize(width: 130, height: 130) }
        return CGSize(width: 130, height: min(200, 130 * page.height / page.width) + 24)
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        insetForSectionAt section: Int) -> UIEdgeInsets {
        UIEdgeInsets(top: 8, left: 14, bottom: 24, right: 14)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onPick?(indexPath.item)
    }
}

final class PageCell: UICollectionViewCell {
    let picture = UIImageView()
    let label = UILabel()
    var pageID = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFit
        picture.layer.cornerRadius = 4
        picture.clipsToBounds = true
        picture.backgroundColor = .white
        picture.layer.borderColor = Theme.hot.cgColor
        label.font = Theme.font(13)
        label.textAlignment = .center
        contentView.addSubview(picture)
        contentView.addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = CGRect(x: 0, y: 0, width: contentView.bounds.width, height: contentView.bounds.height - 24)
        label.frame = CGRect(x: 0, y: contentView.bounds.height - 22, width: contentView.bounds.width, height: 20)
    }

    func mark(_ on: Bool) {
        picture.layer.borderWidth = on ? 2.5 : 0
        label.textColor = on ? Theme.ink : Theme.muted
    }
}
