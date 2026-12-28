// MyTube: um jeito calmo de assistir YouTube no Mac. Janela nativa (no macOS 26, barra em Liquid Glass)
// com o youtube.com por baixo, restilizado pelo web/estilo.css e com as regras do web/tela.js
// (início = Inscrições, sem Shorts, recomendações ao lado dos comentários). Montar com ./montar.sh.
// Não é afiliado ao YouTube nem ao Google.
import AppKit
import WebKit

let SITE = "https://www.youtube.com"
let ABA_INICIAL = "/feed/subscriptions"
let INICIO = URL(string: SITE + ABA_INICIAL)!
// a aba Música é outro site (o YouTube Music): o "caminho" dela já é o endereço completo
let ABA_MUSICA = "https://music.youtube.com/"
func enderecoDaAba(_ caminho: String) -> URL {
  URL(string: caminho.hasPrefix("https://") ? caminho : SITE + caminho)!
}
// Agente de Safari: o Google recusa login em navegador que ele não reconhece
let AGENTE = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

struct Secao { let nome: String; let simbolo: String; let caminho: String }
let SECOES: [Secao] = [
  Secao(nome: "Inscrições", simbolo: "play.square.stack", caminho: "/feed/subscriptions"),
  Secao(nome: "Assistir mais tarde", simbolo: "clock", caminho: "/playlist?list=WL"),
  Secao(nome: "Indicações", simbolo: "sparkles", caminho: "/"),
  Secao(nome: "Histórico", simbolo: "clock.arrow.circlepath", caminho: "/feed/history"),
  Secao(nome: "Playlists", simbolo: "list.bullet.rectangle", caminho: "/feed/playlists"),
  Secao(nome: "Canais", simbolo: "person.2", caminho: "/feed/channels"),
  Secao(nome: "Música", simbolo: "music.note", caminho: ABA_MUSICA),
]

// hosts que abrem dentro do app; o resto vai pro navegador padrão
func hostDeDentro(_ host: String?) -> Bool {
  guard let h = host?.lowercased() else { return false }
  let dentro = ["youtube.com", "google.com", "google.com.br", "gstatic.com", "googleusercontent.com",
                "youtube-nocookie.com", "ytimg.com", "googlevideo.com", "gg.google.com"]
  return dentro.contains { h == $0 || h.hasSuffix("." + $0) }
}

// Endereço que veio de link de página (descrição, comentário, janela nova) só sai do app se for da web
// ou de e-mail. Sem esse filtro, um link como youtube.com/redirect?q=file:///...app abria qualquer app
// ou arquivo do Mac sem perguntar. Falha apontada pelo vinicius1209 (PR #1), corrigida na 1.0.1.
func abrirForaDoApp(_ u: URL) {
  guard let esquema = u.scheme?.lowercased(), ["http", "https", "mailto"].contains(esquema) else { return }
  NSWorkspace.shared.open(u)
}

func recurso(_ nome: String, _ ext: String) -> String {
  guard let u = Bundle.main.url(forResource: nome, withExtension: ext),
        let s = try? String(contentsOf: u, encoding: .utf8) else { return "" }
  return s
}

func textoDaPaginaJSON() -> String {
  let d = try! JSONSerialization.data(withJSONObject: textosDaPagina(), options: [.sortedKeys])
  return String(data: d, encoding: .utf8)!
}

func textoJS(_ s: String) -> String {
  let d = try! JSONSerialization.data(withJSONObject: [s], options: [])
  let a = String(data: d, encoding: .utf8)!
  return String(a.dropFirst().dropLast())
}

// faixa invisível no topo pra arrastar a janela quando a barra some (modo cinema);
// clique duplo nela faz o zoom, como na barra de título normal
final class Alca: NSView {
  var aoMexer: (() -> Void)?
  override var mouseDownCanMoveWindow: Bool { true }
  override func mouseDown(with e: NSEvent) {
    if e.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: e) }
  }
  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }
  override func mouseMoved(with e: NSEvent) { aoMexer?() }
  override func mouseEntered(with e: NSEvent) { aoMexer?() }
}

final class Ponte: NSObject, WKScriptMessageHandler {
  weak var dono: Janela?
  func userContentController(_ uc: WKUserContentController, didReceive m: WKScriptMessage) { dono?.recebeu(m.body, de: m.webView) }
}

final class AbaExtra {
  let id: String = UUID().uuidString
  var web: WKWebView?
  var url: URL
  var titulo: String
  var ultimaAtividade: Date = Date()
  var tocarAoCarregar: Bool = false
  var congelada: Bool { web == nil }
  init(url: URL, titulo: String, web: WKWebView? = nil) {
    self.url = url
    self.titulo = titulo
    self.web = web
  }
}

final class PaginaWeb: WKWebView {
  weak var dono: Janela?
  override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
    super.willOpenMenu(menu, with: event)
    guard let url = dono?.linkContextoURL, !url.isEmpty, let u = URL(string: url) else { return }
    let item = NSMenuItem(title: tr("Abrir em Nova Aba"), action: #selector(abrirLinkEmNovaAba(_:)), keyEquivalent: "")
    item.target = self
    item.representedObject = u
    item.image = NSImage(systemSymbolName: "plus.rectangle.on.rectangle", accessibilityDescription: nil)
    menu.insertItem(item, at: 0)
    menu.insertItem(.separator(), at: 1)
  }
  @objc private func abrirLinkEmNovaAba(_ sender: NSMenuItem) {
    guard let u = sender.representedObject as? URL else { return }
    dono?.abrirEmNovaAba(u, titulo: dono?.linkContextoTitulo ?? "", emFoco: false)
  }
}

final class BotaoAba: NSView {
  var aoClicar: (() -> Void)?
  var aoFechar: (() -> Void)?
  var aoCongelar: (() -> Void)?
  var aoCongelarOutras: (() -> Void)?
  let ativa: Bool
  let fixa: Bool
  let claro: Bool
  let congelada: Bool
  let icone = NSImageView()
  let rotulo = NSTextField(labelWithString: "")
  let fechar = NSButton()
  private var emCima = false

  init(titulo: String, simbolo: String, ativa: Bool, fixa: Bool, claro: Bool, congelada: Bool = false, dica: String? = nil) {
    self.ativa = ativa
    self.fixa = fixa
    self.claro = claro
    self.congelada = congelada
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 7
    let textoDica = dica ?? titulo
    toolTip = congelada ? "\(textoDica) — \(tr("Aba congelada (clique para carregar)"))" : textoDica
    if congelada && !ativa { alphaValue = 0.72 }

    let simboloEfetivo = (congelada && !fixa) ? "snowflake" : simbolo
    icone.image = NSImage(systemSymbolName: simboloEfetivo, accessibilityDescription: textoDica.isEmpty ? nil : textoDica)
    icone.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: ativa ? .semibold : .regular)
    icone.contentTintColor = ativa ? (claro ? .labelColor : .white) : (claro ? .secondaryLabelColor : NSColor(white: 0.72, alpha: 1))
    icone.translatesAutoresizingMaskIntoConstraints = false
    addSubview(icone)

    if titulo.isEmpty {
      NSLayoutConstraint.activate([
        icone.centerXAnchor.constraint(equalTo: centerXAnchor),
        icone.centerYAnchor.constraint(equalTo: centerYAnchor),
        icone.widthAnchor.constraint(equalToConstant: 14),
        icone.heightAnchor.constraint(equalToConstant: 14),
      ])
    } else {
      rotulo.stringValue = titulo
      rotulo.font = NSFont.systemFont(ofSize: 12, weight: ativa ? .semibold : .regular)
      rotulo.textColor = ativa ? (claro ? .labelColor : .white) : (claro ? .secondaryLabelColor : NSColor(white: 0.76, alpha: 1))
      rotulo.lineBreakMode = .byTruncatingTail
      rotulo.maximumNumberOfLines = 1
      rotulo.translatesAutoresizingMaskIntoConstraints = false
      addSubview(rotulo)

      let padrao = [
        icone.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
        icone.centerYAnchor.constraint(equalTo: centerYAnchor),
        icone.widthAnchor.constraint(equalToConstant: 14),
        icone.heightAnchor.constraint(equalToConstant: 14),
        rotulo.leadingAnchor.constraint(equalTo: icone.trailingAnchor, constant: 6),
        rotulo.centerYAnchor.constraint(equalTo: centerYAnchor),
      ]
      NSLayoutConstraint.activate(padrao)

      if !fixa {
        fechar.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: tr("Fechar aba"))
        fechar.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        fechar.isBordered = false
        fechar.bezelStyle = .inline
        fechar.contentTintColor = ativa ? (claro ? .secondaryLabelColor : NSColor(white: 0.85, alpha: 1)) : (claro ? .tertiaryLabelColor : NSColor(white: 0.58, alpha: 1))
        fechar.target = self
        fechar.action = #selector(clicouFechar)
        fechar.toolTip = tr("Fechar aba")
        fechar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(fechar)
        NSLayoutConstraint.activate([
          fechar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
          fechar.centerYAnchor.constraint(equalTo: centerYAnchor),
          fechar.widthAnchor.constraint(equalToConstant: 16),
          fechar.heightAnchor.constraint(equalToConstant: 16),
          rotulo.trailingAnchor.constraint(equalTo: fechar.leadingAnchor, constant: -4),
        ])
      } else {
        rotulo.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10).isActive = true
      }
    }
    atualizarFundo()
  }
  required init?(coder: NSCoder) { fatalError() }

  func atualizarFundo() {
    if ativa {
      layer?.backgroundColor = (claro ? NSColor.white : NSColor(white: 1.0, alpha: 0.16)).cgColor
      layer?.borderWidth = 0.5
      layer?.borderColor = (claro ? NSColor(white: 0.0, alpha: 0.12) : NSColor(white: 1.0, alpha: 0.16)).cgColor
    } else if emCima {
      layer?.backgroundColor = (claro ? NSColor(white: 0.0, alpha: 0.06) : NSColor(white: 1.0, alpha: 0.08)).cgColor
      layer?.borderWidth = 0
    } else {
      layer?.backgroundColor = NSColor.clear.cgColor
      layer?.borderWidth = 0
    }
  }
  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }
  override func mouseEntered(with event: NSEvent) { emCima = true; atualizarFundo() }
  override func mouseExited(with event: NSEvent) { emCima = false; atualizarFundo() }
  override func mouseDown(with event: NSEvent) { aoClicar?() }
  override func otherMouseDown(with event: NSEvent) {
    if event.buttonNumber == 2 && !fixa { aoFechar?() }
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    guard !fixa else { return nil }
    let m = NSMenu()
    if !congelada {
      let c = NSMenuItem(title: tr("Congelar esta aba"), action: #selector(clicouCongelar), keyEquivalent: "")
      c.target = self
      c.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: nil)
      m.addItem(c)
    }
    let o = NSMenuItem(title: tr("Congelar outras abas"), action: #selector(clicouCongelarOutras), keyEquivalent: "")
    o.target = self
    o.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: nil)
    m.addItem(o)
    m.addItem(.separator())
    let f = NSMenuItem(title: tr("Fechar aba"), action: #selector(clicouFechar), keyEquivalent: "")
    f.target = self
    f.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)
    m.addItem(f)
    return m
  }
  @objc private func clicouCongelar() { aoCongelar?() }
  @objc private func clicouCongelarOutras() { aoCongelarOutras?() }
  @objc private func clicouFechar() { aoFechar?() }
}

extension NSToolbarItem.Identifier {
  static let navegar = NSToolbarItem.Identifier("navegar")
  static let home = NSToolbarItem.Identifier("home")
  static let secoes = NSToolbarItem.Identifier("secoes")
  static let busca = NSToolbarItem.Identifier("busca")
  static let conta = NSToolbarItem.Identifier("conta")
  static let tema = NSToolbarItem.Identifier("tema")
  static let cinema = NSToolbarItem.Identifier("cinema")
}

struct PlaylistPersonalizada {
  let nome: String
  let caminho: String
  var dict: [String: String] { ["nome": nome, "caminho": caminho] }
}

final class PainelPlaylists: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
  weak var dono: Janela?
  var aoSalvar: (() -> Void)?
  let tabela = NSTableView()
  let spinner = NSProgressIndicator()
  let statusLabel = NSTextField(labelWithString: "")
  let btnSalvar = NSButton()
  var itens: [(id: String, nome: String, caminho: String)] = []
  var selecionadas = Set<String>()

  init(dono: Janela) {
    self.dono = dono
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                     styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = tr("Escolher playlists da sua conta")
    w.isReleasedWhenClosed = false
    super.init(window: w)
    montarUI()
    w.center()
  }
  required init?(coder: NSCoder) { fatalError() }

  func montarUI() {
    guard let cv = window?.contentView else { return }

    spinner.style = .spinning
    spinner.controlSize = .small
    spinner.isDisplayedWhenStopped = false
    spinner.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(spinner)

    statusLabel.font = .systemFont(ofSize: 12)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.lineBreakMode = .byWordWrapping
    statusLabel.maximumNumberOfLines = 2
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(statusLabel)

    let colCheck = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sel"))
    colCheck.width = 28
    colCheck.title = ""
    let colNome = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("nome"))
    colNome.width = 370
    colNome.title = ""
    tabela.addTableColumn(colCheck)
    tabela.addTableColumn(colNome)
    tabela.headerView = nil
    tabela.rowHeight = 30
    tabela.dataSource = self
    tabela.delegate = self

    let scroll = NSScrollView()
    scroll.documentView = tabela
    scroll.hasVerticalScroller = true
    scroll.borderType = .bezelBorder
    scroll.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(scroll)

    let btnManual = NSButton(title: tr("Colar link manualmente…"), target: self, action: #selector(clicouManual))
    btnManual.bezelStyle = .rounded
    btnManual.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnManual)

    let btnAtualizar = NSButton(title: tr("Atualizar lista"), target: self, action: #selector(carregar))
    btnAtualizar.bezelStyle = .rounded
    btnAtualizar.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnAtualizar)

    btnSalvar.title = tr("Salvar na barra")
    btnSalvar.keyEquivalent = "\r"
    btnSalvar.bezelStyle = .rounded
    btnSalvar.target = self
    btnSalvar.action = #selector(clicouSalvar)
    btnSalvar.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnSalvar)

    let btnCancelar = NSButton(title: tr("Cancelar"), target: self, action: #selector(clicouCancelar))
    btnCancelar.bezelStyle = .rounded
    btnCancelar.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnCancelar)

    NSLayoutConstraint.activate([
      spinner.topAnchor.constraint(equalTo: cv.topAnchor, constant: 15),
      spinner.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
      statusLabel.centerYAnchor.constraint(equalTo: spinner.centerYAnchor),
      statusLabel.leadingAnchor.constraint(equalTo: spinner.trailingAnchor, constant: 8),
      statusLabel.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),

      scroll.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 12),
      scroll.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
      scroll.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),
      scroll.bottomAnchor.constraint(equalTo: btnManual.topAnchor, constant: -12),

      btnManual.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
      btnManual.bottomAnchor.constraint(equalTo: cv.bottomAnchor, constant: -14),
      btnAtualizar.leadingAnchor.constraint(equalTo: btnManual.trailingAnchor, constant: 8),
      btnAtualizar.centerYAnchor.constraint(equalTo: btnManual.centerYAnchor),

      btnSalvar.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),
      btnSalvar.centerYAnchor.constraint(equalTo: btnManual.centerYAnchor),
      btnCancelar.trailingAnchor.constraint(equalTo: btnSalvar.leadingAnchor, constant: -8),
      btnCancelar.centerYAnchor.constraint(equalTo: btnManual.centerYAnchor),
    ])
  }

  func abrir(aoSalvar: (() -> Void)?) {
    self.aoSalvar = aoSalvar
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
    carregar()
  }

  @objc func carregar() {
    guard let d = dono else { return }
    statusLabel.stringValue = tr("Carregando suas playlists…")
    spinner.startAnimation(nil)
    btnSalvar.isEnabled = false
    let jaNaBarra = Set(d.playlistsPersonalizadas.map { $0.caminho })
    selecionadas = jaNaBarra

    d.buscarPlaylistsDaConta { [weak self] lista in
      guard let self = self else { return }
      self.spinner.stopAnimation(nil)
      self.itens = lista.map { ($0.id, $0.nome, "/playlist?list=" + $0.id) }
      // garante que playlists salvas anteriormente também apareçam marcadas
      for p in d.playlistsPersonalizadas where !self.itens.contains(where: { $0.caminho == p.caminho }) {
        let id = p.caminho.replacingOccurrences(of: "/playlist?list=", with: "")
        self.itens.append((id, p.nome, p.caminho))
      }
      self.tabela.reloadData()
      self.btnSalvar.isEnabled = true
      if self.itens.isEmpty {
        self.statusLabel.stringValue = tr("Nenhuma playlist encontrada. Verifique se você está logado na sua conta.")
      } else {
        self.statusLabel.stringValue = "\(self.itens.count) playlists"
      }
    }
  }

  @objc func alternouCheck(_ sender: NSButton) {
    let r = sender.tag
    guard r >= 0, r < itens.count else { return }
    let caminho = itens[r].caminho
    if sender.state == .on { selecionadas.insert(caminho) } else { selecionadas.remove(caminho) }
  }

  @objc func clicouSalvar() {
    guard let d = dono else { return }
    let atuais = Dictionary(uniqueKeysWithValues: d.playlistsPersonalizadas.map { ($0.caminho, $0) })
    let mapaItens = Dictionary(uniqueKeysWithValues: itens.map { ($0.caminho, $0.nome) })

    // remove as que foram desmarcadas
    for (c, _) in atuais where !selecionadas.contains(c) {
      d.removerPlaylistPersonalizada(c)
    }
    // adiciona as novas marcadas
    var novas = d.playlistsPersonalizadas
    var ordem = d.ordemAbas
    for item in itens where selecionadas.contains(item.caminho) && !novas.contains(where: { $0.caminho == item.caminho }) {
      let nome = mapaItens[item.caminho] ?? item.nome
      novas.append(PlaylistPersonalizada(nome: nome, caminho: item.caminho))
      if !ordem.isEmpty && !ordem.contains(item.caminho) { ordem.append(item.caminho) }
    }
    d.salvarPlaylistsPersonalizadas(novas)
    if !ordem.isEmpty { d.salvarOrdemAbas(ordem) }
    d.montarAbas()
    aoSalvar?()
    window?.close()
  }

  @objc func clicouManual() {
    let cb = aoSalvar
    window?.close()
    dono?.abrirDialogoPlaylistManual(aoConcluir: cb)
  }

  @objc func clicouCancelar() { window?.close() }

  func numberOfRows(in tableView: NSTableView) -> Int { itens.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard row < itens.count else { return nil }
    let item = itens[row]
    if tableColumn?.identifier.rawValue == "sel" {
      let cb = NSButton(checkboxWithTitle: "", target: self, action: #selector(alternouCheck(_:)))
      cb.tag = row
      cb.state = selecionadas.contains(item.caminho) ? .on : .off
      return cb
    }
    let cel = NSView()
    let iv = NSImageView()
    iv.image = NSImage(systemSymbolName: "music.note.list", accessibilityDescription: nil)
    iv.translatesAutoresizingMaskIntoConstraints = false
    let tf = NSTextField(labelWithString: item.nome)
    tf.font = .systemFont(ofSize: 13)
    tf.lineBreakMode = .byTruncatingTail
    tf.translatesAutoresizingMaskIntoConstraints = false
    cel.addSubview(iv)
    cel.addSubview(tf)
    NSLayoutConstraint.activate([
      iv.leadingAnchor.constraint(equalTo: cel.leadingAnchor, constant: 4),
      iv.centerYAnchor.constraint(equalTo: cel.centerYAnchor),
      iv.widthAnchor.constraint(equalToConstant: 18),
      tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8),
      tf.trailingAnchor.constraint(equalTo: cel.trailingAnchor, constant: -8),
      tf.centerYAnchor.constraint(equalTo: cel.centerYAnchor),
    ])
    return cel
  }
}

final class PainelBarra: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
  weak var dono: Janela?
  let tabela = NSTableView()
  let btnSubir = NSButton()
  let btnDescer = NSButton()
  let btnRemover = NSButton()
  private let tipoArraste = NSPasteboard.PasteboardType("app.mytube.mac.barra-item")

  init(dono: Janela) {
    self.dono = dono
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
                     styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = tr("Organizar barra de abas")
    w.isReleasedWhenClosed = false
    super.init(window: w)
    montarUI()
    w.center()
  }
  required init?(coder: NSCoder) { fatalError() }

  func montarUI() {
    guard let cv = window?.contentView else { return }
    let dica = NSTextField(labelWithString: tr("Arraste os itens ou use ↑ ↓ para reordenar"))
    dica.font = .systemFont(ofSize: 12)
    dica.textColor = .secondaryLabelColor
    dica.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(dica)

    let colCheck = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("visivel"))
    colCheck.width = 28
    colCheck.title = ""
    let colNome = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("nome"))
    colNome.width = 390
    colNome.title = ""
    tabela.addTableColumn(colCheck)
    tabela.addTableColumn(colNome)
    tabela.headerView = nil
    tabela.rowHeight = 32
    tabela.dataSource = self
    tabela.delegate = self
    tabela.registerForDraggedTypes([tipoArraste])
    tabela.selectionHighlightStyle = .regular
    tabela.target = self
    tabela.action = #selector(atualizarBotoes)

    let scroll = NSScrollView()
    scroll.documentView = tabela
    scroll.hasVerticalScroller = true
    scroll.borderType = .bezelBorder
    scroll.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(scroll)

    let btnAdd = NSButton(title: "+ " + tr("Adicionar playlist à barra…"), target: self, action: #selector(clicouAdd))
    btnAdd.bezelStyle = .rounded
    btnAdd.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnAdd)

    btnRemover.title = tr("Remover")
    btnRemover.target = self
    btnRemover.action = #selector(clicouRemover)
    btnRemover.bezelStyle = .rounded
    btnRemover.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnRemover)

    btnSubir.image = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: tr("Subir"))
    btnSubir.toolTip = tr("Subir")
    btnSubir.target = self
    btnSubir.action = #selector(clicouSubir)
    btnSubir.bezelStyle = .rounded
    btnSubir.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnSubir)

    btnDescer.image = NSImage(systemSymbolName: "arrow.down", accessibilityDescription: tr("Descer"))
    btnDescer.toolTip = tr("Descer")
    btnDescer.target = self
    btnDescer.action = #selector(clicouDescer)
    btnDescer.bezelStyle = .rounded
    btnDescer.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnDescer)

    let btnPadrao = NSButton(title: tr("Restaurar padrão"), target: self, action: #selector(clicouPadrao))
    btnPadrao.bezelStyle = .rounded
    btnPadrao.translatesAutoresizingMaskIntoConstraints = false
    cv.addSubview(btnPadrao)

    NSLayoutConstraint.activate([
      dica.topAnchor.constraint(equalTo: cv.topAnchor, constant: 14),
      dica.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
      dica.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),

      scroll.topAnchor.constraint(equalTo: dica.bottomAnchor, constant: 10),
      scroll.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
      scroll.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),
      scroll.bottomAnchor.constraint(equalTo: btnAdd.topAnchor, constant: -12),

      btnAdd.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
      btnAdd.bottomAnchor.constraint(equalTo: btnPadrao.topAnchor, constant: -10),

      btnDescer.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),
      btnDescer.centerYAnchor.constraint(equalTo: btnAdd.centerYAnchor),
      btnSubir.trailingAnchor.constraint(equalTo: btnDescer.leadingAnchor, constant: -6),
      btnSubir.centerYAnchor.constraint(equalTo: btnAdd.centerYAnchor),
      btnRemover.trailingAnchor.constraint(equalTo: btnSubir.leadingAnchor, constant: -8),
      btnRemover.centerYAnchor.constraint(equalTo: btnAdd.centerYAnchor),

      btnPadrao.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
      btnPadrao.bottomAnchor.constraint(equalTo: cv.bottomAnchor, constant: -14),
    ])
    atualizarBotoes()
  }

  func recarregar(selecionar linha: Int? = nil) {
    tabela.reloadData()
    if let l = linha, l >= 0, l < (dono?.todasSecoes.count ?? 0) {
      tabela.selectRowIndexes(IndexSet(integer: l), byExtendingSelection: false)
    }
    atualizarBotoes()
  }

  @objc func atualizarBotoes() {
    guard let d = dono else { return }
    let r = tabela.selectedRow
    let itens = d.todasSecoes
    let tem = r >= 0 && r < itens.count
    btnSubir.isEnabled = tem && r > 0
    btnDescer.isEnabled = tem && r < itens.count - 1
    btnRemover.isEnabled = tem && d.ehPlaylistPersonalizada(itens[r].caminho)
  }

  @objc func clicouSubir() {
    let r = tabela.selectedRow
    guard r > 0 else { return }
    dono?.moverAba(de: r, para: r - 1)
    recarregar(selecionar: r - 1)
  }
  @objc func clicouDescer() {
    guard let d = dono else { return }
    let r = tabela.selectedRow
    guard r >= 0, r + 1 < d.todasSecoes.count else { return }
    d.moverAba(de: r, para: r + 1)
    recarregar(selecionar: r + 1)
  }
  @objc func clicouRemover() {
    guard let d = dono else { return }
    let r = tabela.selectedRow
    guard r >= 0, r < d.todasSecoes.count else { return }
    d.removerPlaylistPersonalizada(d.todasSecoes[r].caminho)
    recarregar()
  }
  @objc func clicouAdd() {
    dono?.abrirDialogoAdicionarPlaylist { [weak self] in self?.recarregar() }
  }
  @objc func clicouPadrao() {
    dono?.restaurarBarraPadrao()
    recarregar()
  }
  @objc func alternouCheck(_ sender: NSButton) {
    guard let d = dono else { return }
    let r = sender.tag
    guard r >= 0, r < d.todasSecoes.count else { return }
    let caminho = d.todasSecoes[r].caminho
    guard caminho != ABA_INICIAL else { sender.state = .on; return }
    d.definirVisibilidadeAba(caminho, visivel: sender.state == .on)
  }

  func numberOfRows(in tableView: NSTableView) -> Int { dono?.todasSecoes.count ?? 0 }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard let d = dono, row < d.todasSecoes.count else { return nil }
    let s = d.todasSecoes[row]
    let fixa = s.caminho == ABA_INICIAL
    if tableColumn?.identifier.rawValue == "visivel" {
      let cb = NSButton(checkboxWithTitle: "", target: self, action: #selector(alternouCheck(_:)))
      cb.tag = row
      cb.state = (fixa || !d.abasOcultas.contains(s.caminho)) ? .on : .off
      cb.isEnabled = !fixa
      if fixa { cb.toolTip = tr("Inscrições fica sempre na barra") }
      return cb
    }
    let cel = NSView()
    let iv = NSImageView()
    iv.image = NSImage(systemSymbolName: s.simbolo, accessibilityDescription: nil)
    iv.translatesAutoresizingMaskIntoConstraints = false
    let tf = NSTextField(labelWithString: d.ehPlaylistPersonalizada(s.caminho) ? s.nome : tr(s.nome))
    tf.font = .systemFont(ofSize: 13)
    tf.lineBreakMode = .byTruncatingTail
    tf.translatesAutoresizingMaskIntoConstraints = false
    cel.addSubview(iv)
    cel.addSubview(tf)
    NSLayoutConstraint.activate([
      iv.leadingAnchor.constraint(equalTo: cel.leadingAnchor, constant: 4),
      iv.centerYAnchor.constraint(equalTo: cel.centerYAnchor),
      iv.widthAnchor.constraint(equalToConstant: 18),
      tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8),
      tf.trailingAnchor.constraint(equalTo: cel.trailingAnchor, constant: -8),
      tf.centerYAnchor.constraint(equalTo: cel.centerYAnchor),
    ])
    return cel
  }

  func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
    let pb = NSPasteboardItem()
    pb.setString("\(row)", forType: tipoArraste)
    return pb
  }
  func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
    if dropOperation == .above { return .move }
    return []
  }
  func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
    guard let s = info.draggingPasteboard.string(forType: tipoArraste), let origem = Int(s) else { return false }
    let destino = origem < row ? row - 1 : row
    dono?.moverAba(de: origem, para: destino)
    recarregar(selecionar: destino)
    return true
  }
}

final class Janela: NSWindowController, NSMenuDelegate, NSToolbarDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, NSSearchFieldDelegate {
  // uma página do YouTube por aba: trocar de aba só troca qual página está à vista.
  // web é sempre a página da aba à vista.
  var web: WKWebView
  var paginas: [String: WKWebView] = [:]
  var abaAtual = ABA_INICIAL
  var ultimaSecaoUsada: String? = nil
  var abasExtras: [AbaExtra] = []
  var abaExtraAtivaID: String? = nil
  var linkContextoURL = ""
  var linkContextoTitulo = ""
  let barraAbas = NSVisualEffectView()
  let pilhaAbas = NSStackView()
  let rolagemAbas = NSScrollView()
  let bordaBarraAbas = NSView()
  let botaoNovaAba = NSButton()
  let alturaBarraAbasFixa: CGFloat = 32
  var barraAbasVisivel: Bool { !cinema }
  var alturaBarraAbasAtual: CGFloat { barraAbasVisivel ? alturaBarraAbasFixa : 0 }
  let conteudo = WKUserContentController()
  let fundo = NSView()
  // observadores de cada página, liberados junto com ela (antes só cresciam)
  var olhos: [ObjectIdentifier: [NSKeyValueObservation]] = [:]
  // páginas de trás que o macOS fechou pra liberar memória: recarregam só quando voltarem à vista
  var caidas = Set<ObjectIdentifier>()
  var filaPre: [String] = []
  weak var carregandoPre: WKWebView?
  var comecouPre = false
  var relogioCongelar: Timer?
  let navegar = NSSegmentedControl()
  let secoes = NSSegmentedControl()
  var botaoHome: NSToolbarItem?
  var painelBarra: PainelBarra?
  var painelPlaylists: PainelPlaylists?
  var busca: NSSearchToolbarItem?
  var botaoTema: NSToolbarItem?
  var botaoCinema: NSToolbarItem?
  var botaoConta: NSMenuToolbarItem?
  let menuConta = NSMenu()
  var fotoContaURL = ""
  var cinema = false
  let ponte = Ponte()
  let alca = Alca()

  static func porScript(_ uc: WKUserContentController, claro: Bool) {
    uc.removeAllUserScripts()
    let semRec = UserDefaults.standard.bool(forKey: "semRecomendacoes")
    let fonte = "if (/(^|\\.)youtube\\.com$/.test(location.hostname) && location.hostname !== 'music.youtube.com') {\nconst TELA_CLARO = \(claro);\nconst TELA_SEM_REC = \(semRec);\nconst TELA_TEXTOS = \(textoDaPaginaJSON());\nconst TELA_CSS = \(textoJS(recurso("estilo", "css")));\n\(recurso("tela", "js"))\n}"
    uc.addUserScript(WKUserScript(source: fonte, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    // no YouTube Music o estilo do MyTube não entra (quebraria a página dele): só some a barra de rolagem,
    // como no resto do app. A rolagem continua pelo trackpad e pelo mouse.
    let musica = """
      if (location.hostname === 'music.youtube.com') {
        const s = document.createElement('style');
        s.textContent = 'html, body, * { scrollbar-width: none !important; } ::-webkit-scrollbar { display: none !important; width: 0 !important; height: 0 !important; }';
        (document.head || document.documentElement).appendChild(s);
      }
      """
    uc.addUserScript(WKUserScript(source: musica, injectionTime: .atDocumentStart, forMainFrameOnly: true))
  }

  var claro: Bool { UserDefaults.standard.bool(forKey: "temaClaro") }

  // todas as páginas dividem o mesmo script (estilo + tela.js) e os mesmos dados (login, cookies)
  static func novaPagina(_ uc: WKUserContentController) -> WKWebView {
    let cfg = WKWebViewConfiguration()
    cfg.userContentController = uc
    cfg.websiteDataStore = .default()
    cfg.preferences.isElementFullscreenEnabled = true
    cfg.mediaTypesRequiringUserActionForPlayback = []
    cfg.allowsAirPlayForMediaPlayback = true
    let v = PaginaWeb(frame: .zero, configuration: cfg)
    v.customUserAgent = AGENTE
    v.allowsBackForwardNavigationGestures = true
    v.allowsMagnification = true
    if #available(macOS 13.3, *) { v.isInspectable = true }
    // zoom da interface (⌘+ ⌘− ⌘0), salvo entre aberturas
    let zoomSalvo = UserDefaults.standard.double(forKey: "zoom")
    v.pageZoom = zoomSalvo > 0 ? zoomSalvo : 1
    v.setValue(false, forKey: "drawsBackground")
    return v
  }

  init() {
    Janela.porScript(conteudo, claro: UserDefaults.standard.bool(forKey: "temaClaro"))
    conteudo.add(ponte, name: "tela")
    web = Janela.novaPagina(conteudo)

    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                     styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                     backing: .buffered, defer: false)
    w.title = "MyTube"
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent = true
    w.titlebarSeparatorStyle = .none
    w.toolbarStyle = .unified

    w.minSize = NSSize(width: 820, height: 560)
    // a página ocupa tudo; a alça fica por cima, no topo: o vazio da barra de vidro deixa o clique
    // passar pra página, então sem ela não dá pra arrastar a janela (nem com a barra, nem no modo cinema)
    w.tabbingMode = .disallowed
    super.init(window: w)
    fundo.addSubview(alca)
    w.contentView = fundo
    w.delegate = self
    if !w.setFrameUsingName("JanelaMyTube") { w.center() }
    w.setFrameAutosaveName("JanelaMyTube")

    let barra = NSToolbar(identifier: "barra")
    barra.delegate = self
    barra.displayMode = .iconOnly
    barra.allowsUserCustomization = false
    barra.centeredItemIdentifiers = [.secoes]
    w.toolbar = barra

    ponte.dono = self
    // mouse no topo só importa no modo cinema (mostra os controles), e no máximo a cada 0,15 s
    var ultimoMexer = Date.distantPast
    alca.aoMexer = { [weak self] in
      guard let self = self, self.cinema, Date().timeIntervalSince(ultimoMexer) > 0.15 else { return }
      ultimoMexer = Date()
      self.web.evaluateJavaScript("window.telaMostrarControles && window.telaMostrarControles()")
    }
    posicionarAlca()
    configurarBarraAbas()
    let urlInicial = restaurarSessao()
    prepararPagina(web)
    paginas[abaAtual] = web
    montarAbas()
    atualizarBarraAbas()
    mostrar(web)
    aplicarTemaNaJanela()
    avisarIdiomaAoYouTube { [weak self] in self?.web.load(URLRequest(url: urlInicial)) }
    // a cada 60 s, congela automaticamente abas de vídeo paradas há mais que o limite escolhido
    relogioCongelar = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.verificarCongelamentoAutomatico() }
    ligarDepuracao()
  }

  // ---------- páginas por aba e pré-carregamento ----------
  var todasAsPaginas: [WKWebView] { Array(paginas.values) + abasExtras.compactMap { $0.web } }

  func configurarBarraAbas() {
    barraAbas.material = .headerView
    barraAbas.blendingMode = .withinWindow
    barraAbas.state = .active
    barraAbas.isHidden = true

    bordaBarraAbas.wantsLayer = true
    barraAbas.addSubview(bordaBarraAbas)

    rolagemAbas.drawsBackground = false
    rolagemAbas.hasVerticalScroller = false
    rolagemAbas.hasHorizontalScroller = false
    rolagemAbas.borderType = .noBorder
    rolagemAbas.automaticallyAdjustsContentInsets = false

    pilhaAbas.orientation = .horizontal
    pilhaAbas.alignment = .centerY
    pilhaAbas.spacing = 4
    pilhaAbas.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
    pilhaAbas.translatesAutoresizingMaskIntoConstraints = false

    let doc = NSView(frame: .zero)
    doc.translatesAutoresizingMaskIntoConstraints = false
    doc.addSubview(pilhaAbas)
    NSLayoutConstraint.activate([
      pilhaAbas.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
      pilhaAbas.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
      pilhaAbas.topAnchor.constraint(equalTo: doc.topAnchor),
      pilhaAbas.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
      pilhaAbas.heightAnchor.constraint(equalToConstant: alturaBarraAbasFixa),
    ])
    rolagemAbas.documentView = doc
    barraAbas.addSubview(rolagemAbas)

    botaoNovaAba.image = NSImage(systemSymbolName: "plus", accessibilityDescription: tr("Nova Aba"))
    botaoNovaAba.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
    botaoNovaAba.isBordered = false
    botaoNovaAba.target = self
    botaoNovaAba.action = #selector(novaAbaVazia)
    botaoNovaAba.toolTip = tr("Nova aba de vídeo (⌘T)")
    barraAbas.addSubview(botaoNovaAba)

    fundo.addSubview(barraAbas, positioned: .below, relativeTo: alca)
    posicionarBarraAbas()
  }

  func posicionarBarraAbas() {
    guard let w = window else { return }
    let barraTopo = max(0, w.frame.height - w.contentLayoutRect.height)
    let visivel = barraAbasVisivel
    barraAbas.isHidden = !visivel
    if visivel {
      barraAbas.frame = NSRect(x: 0, y: max(0, fundo.bounds.height - barraTopo - alturaBarraAbasFixa),
                               width: fundo.bounds.width, height: alturaBarraAbasFixa)
      bordaBarraAbas.frame = NSRect(x: 0, y: 0, width: barraAbas.bounds.width, height: 1)
      bordaBarraAbas.layer?.backgroundColor = (claro ? NSColor(white: 0.0, alpha: 0.10) : NSColor(white: 1.0, alpha: 0.12)).cgColor
      botaoNovaAba.frame = NSRect(x: barraAbas.bounds.width - 34, y: 3, width: 26, height: 26)
      rolagemAbas.frame = NSRect(x: 0, y: 0, width: max(0, barraAbas.bounds.width - 38), height: alturaBarraAbasFixa)
      botaoNovaAba.contentTintColor = claro ? .labelColor : NSColor(white: 0.85, alpha: 1)
    }
    for v in todasAsPaginas { ajustarMolduraDaPagina(v) }
  }

  func atualizarBarraAbas() {
    pilhaAbas.arrangedSubviews.forEach { pilhaAbas.removeArrangedSubview($0); $0.removeFromSuperview() }
    posicionarBarraAbas()

    let secaoAtual = todasSecoes.first { $0.caminho == abaAtual } ?? SECOES[0]
    let btnSecao = BotaoAba(titulo: "", simbolo: abaExtraAtivaID == nil ? "house.fill" : "house",
                            ativa: abaExtraAtivaID == nil, fixa: true, claro: claro,
                            dica: nomeDaSecao(secaoAtual))
    btnSecao.translatesAutoresizingMaskIntoConstraints = false
    btnSecao.heightAnchor.constraint(equalToConstant: 24).isActive = true
    btnSecao.widthAnchor.constraint(equalToConstant: 30).isActive = true
    btnSecao.aoClicar = { [weak self] in
      guard let self = self else { return }
      if self.abaExtraAtivaID != nil {
        self.voltarParaSecaoAtual()
      } else {
        self.irParaHome()
      }
    }
    pilhaAbas.addArrangedSubview(btnSecao)

    if !abasExtras.isEmpty {
      let separador = NSView()
      separador.wantsLayer = true
      separador.layer?.backgroundColor = (claro ? NSColor(white: 0, alpha: 0.15) : NSColor(white: 1, alpha: 0.16)).cgColor
      separador.translatesAutoresizingMaskIntoConstraints = false
      NSLayoutConstraint.activate([
        separador.widthAnchor.constraint(equalToConstant: 1),
        separador.heightAnchor.constraint(equalToConstant: 16),
      ])
      pilhaAbas.addArrangedSubview(separador)
    }

    for aba in abasExtras {
      let ativa = abaExtraAtivaID == aba.id
      let tituloLimpo = aba.titulo.isEmpty ? (aba.congelada ? tr("Vídeo") : tr("Carregando…")) : aba.titulo
      let simbolo = aba.congelada ? "snowflake" : (ativa ? "play.rectangle.fill" : "play.rectangle")
      let btn = BotaoAba(titulo: tituloLimpo, simbolo: simbolo,
                         ativa: ativa, fixa: false, claro: claro, congelada: aba.congelada)
      btn.translatesAutoresizingMaskIntoConstraints = false
      btn.heightAnchor.constraint(equalToConstant: 24).isActive = true
      let w = btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 110)
      w.priority = .defaultHigh
      w.isActive = true
      btn.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
      btn.aoClicar = { [weak self] in self?.ativarAbaExtra(aba.id, tocarSeCongelada: true) }
      btn.aoFechar = { [weak self] in self?.fecharAbaExtra(aba.id) }
      btn.aoCongelar = { [weak self] in self?.congelarAbaExtra(aba.id) }
      btn.aoCongelarOutras = { [weak self] in self?.congelarOutrasAbas(exceto: aba.id) }
      pilhaAbas.addArrangedSubview(btn)
    }
    pilhaAbas.layoutSubtreeIfNeeded()
    if let doc = rolagemAbas.documentView {
      let tamanho = pilhaAbas.fittingSize
      doc.frame = NSRect(x: 0, y: 0, width: max(rolagemAbas.bounds.width, tamanho.width), height: alturaBarraAbasFixa)
    }
  }

  func ajustarMolduraDaPagina(_ v: WKWebView) {
    guard let w = window else { return }
    let barraTopo = max(0, w.frame.height - w.contentLayoutRect.height)
    if barraAbasVisivel {
      let topoOcupado = barraTopo + alturaBarraAbasFixa
      v.frame = NSRect(x: 0, y: 0, width: fundo.bounds.width, height: max(0, fundo.bounds.height - topoOcupado))
    } else if paginaDaMusica(v) {
      v.frame = NSRect(x: 0, y: 0, width: fundo.bounds.width, height: max(0, fundo.bounds.height - barraTopo))
    } else {
      v.frame = fundo.bounds
    }
    v.autoresizingMask = [.width, .height]
  }

  func prepararPagina(_ v: WKWebView) {
    if let pw = v as? PaginaWeb { pw.dono = self }
    ajustarMolduraDaPagina(v)
    v.navigationDelegate = self
    v.uiDelegate = self
    v.underPageBackgroundColor = corDeFundo
    v.appearance = aparenciaDaPagina(v)
    // páginas inativas ficam escondidas (isHidden) para interromper renderização de GPU e economizar RAM;
    // exceção: a aba Música usa alphaValue = 0 quando em segundo plano para nunca cortar o áudio.
    v.isHidden = true
    v.alphaValue = 1
    fundo.addSubview(v, positioned: .below, relativeTo: nil)
    olhos[ObjectIdentifier(v)] = [
      v.observe(\.url, options: [.new]) { [weak self, weak v] _, _ in
        guard let self = self, let v = v else { return }
        if let aba = self.abasExtras.first(where: { $0.web === v }), let u = v.url, hostDeDentro(u.host) {
          aba.url = u
        }
        if v === self.web {
          self.marcarSecao()
          self.salvarSessao()
        }
      },
      v.observe(\.title, options: [.new]) { [weak self, weak v] _, _ in
        guard let self = self, let v = v else { return }
        self.atualizarTituloDaAbaExtra(v)
      },
      v.observe(\.canGoBack) { [weak self, weak v] _, _ in if let self = self, v === self.web { self.atualizarSetas() } },
      v.observe(\.canGoForward) { [weak self, weak v] _, _ in if let self = self, v === self.web { self.atualizarSetas() } },
    ]
  }

  func atualizarTituloDaAbaExtra(_ v: WKWebView) {
    guard let aba = abasExtras.first(where: { $0.web === v }) else { return }
    var t = (v.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    for sufixo in [" - YouTube", " - YouTube Music"] where t.hasSuffix(sufixo) {
      t = String(t.dropLast(sufixo.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if t.isEmpty { return }
    if aba.titulo != t {
      aba.titulo = t
      atualizarBarraAbas()
      salvarSessao()
    }
  }

  // a página do YouTube Music fica abaixo da barra de vidro, em vez de por baixo dela
  var paginaMusica: WKWebView? { paginas[ABA_MUSICA] }
  func paginaDaMusica(_ v: WKWebView) -> Bool { v === paginaMusica }
  func ajustarMolduraDaMusica() {
    guard let v = paginaMusica else { return }
    ajustarMolduraDaPagina(v)
  }
  func mostrar(_ v: WKWebView) {
    let ref: NSView = barraAbasVisivel ? barraAbas : alca
    fundo.addSubview(v, positioned: .below, relativeTo: ref)   // vai pra frente das outras páginas
    for p in todasAsPaginas where p !== v {
      if paginaDaMusica(p) || abasExtras.contains(where: { $0.web === p }) {
        p.isHidden = false
        p.alphaValue = 0
      } else {
        p.isHidden = true
        p.alphaValue = 1
      }
    }
    v.isHidden = false
    v.alphaValue = 1
  }

  // ---------- abas extras para múltiplos vídeos (lazy / congelamento estilo TabFreeze) ----------
  @objc func novaAbaVazia() {
    abrirEmNovaAba(INICIO, emFoco: true)
  }

  func abrirEmNovaAba(_ url: URL, titulo: String = "", emFoco: Bool = true) {
    var destino = url
    if hostDeDentro(url.host), url.path.hasPrefix("/shorts/") {
      let id = url.path.dropFirst("/shorts/".count).split(separator: "/").first.map(String.init) ?? ""
      let valido = !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
      if let u = URL(string: SITE + (valido ? "/watch?v=" + id : ABA_INICIAL)) { destino = u }
    }
    if emFoco, destino.path == "/watch",
       let videoID = URLComponents(url: destino, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value,
       !videoID.isEmpty,
       let existente = abasExtras.first(where: { aba in
         let u = (aba.web?.url).flatMap { hostDeDentro($0.host) ? $0 : nil } ?? aba.url
         return u.path == "/watch" && URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value == videoID
       }) {
      ativarAbaExtra(existente.id, tocarSeCongelada: true)
      return
    }
    let tituloInicial = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
    let rotulo = tituloInicial.isEmpty ? (emFoco ? tr("Carregando…") : tr("Vídeo")) : tituloInicial
    let aba = AbaExtra(url: destino, titulo: rotulo, web: nil)
    abasExtras.append(aba)
    if emFoco {
      ativarAbaExtra(aba.id, tocarSeCongelada: true)
    } else {
      // aberta em segundo plano: fica congelada (0 MB de WebView) até o usuário entrar na guia
      atualizarBarraAbas()
      salvarSessao()
    }
  }

  func ativarAbaExtra(_ id: String, tocarSeCongelada: Bool = true) {
    guard let aba = abasExtras.first(where: { $0.id == id }) else { return }
    if cinema { sairCinema() }
    if abaExtraAtivaID != id {
      if let idAnt = abaExtraAtivaID, let ant = abasExtras.first(where: { $0.id == idAnt }) {
        ant.ultimaAtividade = Date()
      }
    }
    if aba.web == nil {
      let v = Janela.novaPagina(conteudo)
      aba.web = v
      prepararPagina(v)
      aba.tocarAoCarregar = tocarSeCongelada && aba.url.path == "/watch"
      v.load(URLRequest(url: aba.url))
    }
    guard let v = aba.web else { return }
    abaExtraAtivaID = id
    aba.ultimaAtividade = Date()
    web = v
    if caidas.remove(ObjectIdentifier(web)) != nil { web.reload() }
    atualizarBarraAbas()
    mostrar(web)
    aplicarTemaNaJanela()
    atualizarSetas()
    marcarSecao()
    avisarAlturaDaBarra(forcar: true, em: web)
    window?.makeFirstResponder(web)
    salvarSessao()
  }

  func voltarParaSecaoAtual() {
    if cinema { sairCinema() }
    if let idAnt = abaExtraAtivaID, let ant = abasExtras.first(where: { $0.id == idAnt }) {
      ant.ultimaAtividade = Date()
    }
    abaExtraAtivaID = nil
    let v = paginas[abaAtual] ?? criarPagina(abaAtual)
    if caidas.remove(ObjectIdentifier(v)) != nil { v.reload() }
    web = v
    atualizarBarraAbas()
    mostrar(v)
    aplicarTemaNaJanela()
    atualizarSetas()
    marcarSecao()
    avisarAlturaDaBarra(forcar: true, em: v)
    window?.makeFirstResponder(v)
    salvarSessao()
  }

  func congelarAbaExtra(_ id: String) {
    guard id != abaExtraAtivaID, let aba = abasExtras.first(where: { $0.id == id }) else { return }
    if let v = aba.web {
      if let u = v.url, hostDeDentro(u.host) { aba.url = u }
      atualizarTituloDaAbaExtra(v)
      pausarVideos(v)
      v.stopLoading()
      v.loadHTMLString("", baseURL: nil)
      v.removeFromSuperview()
      olhos[ObjectIdentifier(v)] = nil
      caidas.remove(ObjectIdentifier(v))
      aba.web = nil
      aba.tocarAoCarregar = false
    }
    atualizarBarraAbas()
    salvarSessao()
  }

  func congelarOutrasAbas(exceto id: String) {
    for aba in abasExtras where aba.id != id && aba.id != abaExtraAtivaID && !aba.congelada {
      congelarAbaExtra(aba.id)
    }
  }

  var minutosCongelar: Int {
    guard UserDefaults.standard.object(forKey: "congelarMinutos") != nil else { return 15 }
    return UserDefaults.standard.integer(forKey: "congelarMinutos")
  }
  @objc func escolherCongelar(_ m: NSMenuItem) {
    UserDefaults.standard.set(m.tag, forKey: "congelarMinutos")
  }
  func verificarCongelamentoAutomatico() {
    let min = minutosCongelar
    guard min > 0 else { return }
    let limite = TimeInterval(min * 60)
    let agora = Date()
    for aba in abasExtras where !aba.congelada && aba.id != abaExtraAtivaID {
      if agora.timeIntervalSince(aba.ultimaAtividade) >= limite, let v = aba.web {
        v.evaluateJavaScript("Array.from(document.querySelectorAll('audio,video')).some(m => !m.paused && !m.ended)") { [weak self, weak aba] r, _ in
          guard let self = self, let aba = aba, !aba.congelada, aba.id != self.abaExtraAtivaID else { return }
          if (r as? Bool) == true {
            aba.ultimaAtividade = Date()
          } else {
            self.congelarAbaExtra(aba.id)
          }
        }
      }
    }
  }

  func tocarVideo(_ v: WKWebView) {
    let js = "(function(){var p=document.getElementById('movie_player');if(p&&p.playVideo){p.playVideo();}var vid=document.querySelector('video');if(vid&&vid.paused){var pr=vid.play();if(pr&&pr.catch)pr.catch(function(){});}})()"
    v.evaluateJavaScript(js)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak v] in
      guard let self = self, let v = v, v === self.web else { return }
      v.evaluateJavaScript("(function(){var vid=document.querySelector('video');if(vid&&vid.paused){var p=document.getElementById('movie_player');if(p&&p.playVideo)p.playVideo();else{var pr=vid.play();if(pr&&pr.catch)pr.catch(function(){});}}})()")
    }
  }

  func fecharAbaExtra(_ id: String) {
    guard let idx = abasExtras.firstIndex(where: { $0.id == id }) else { return }
    let aba = abasExtras.remove(at: idx)
    let eraAtiva = (abaExtraAtivaID == id)
    if let v = aba.web {
      pausarVideos(v)
      v.stopLoading()
      v.loadHTMLString("", baseURL: nil)
      v.removeFromSuperview()
      olhos[ObjectIdentifier(v)] = nil
      caidas.remove(ObjectIdentifier(v))
      aba.web = nil
    }

    if eraAtiva {
      if !abasExtras.isEmpty {
        let proximoIdx = min(idx, abasExtras.count - 1)
        abaExtraAtivaID = nil
        ativarAbaExtra(abasExtras[proximoIdx].id, tocarSeCongelada: true)
      } else {
        voltarParaSecaoAtual()
      }
    } else {
      atualizarBarraAbas()
      avisarAlturaDaBarra(forcar: true)
      salvarSessao()
    }
  }

  // ---------- salvar e restaurar sessão (home/seção + guias congeladas) ----------
  func salvarSessao() {
    var dados: [String: Any] = ["secaoAtual": abaAtual]
    if let u = paginas[abaAtual]?.url, hostDeDentro(u.host) {
      dados["urlSecaoAtual"] = u.absoluteString
    }
    let extras: [[String: String]] = abasExtras.map { aba in
      let u = (aba.web?.url).flatMap { hostDeDentro($0.host) ? $0 : nil } ?? aba.url
      return ["url": u.absoluteString, "titulo": aba.titulo]
    }
    dados["abasExtras"] = extras
    UserDefaults.standard.set(dados, forKey: "sessaoMyTube")
  }

  func restaurarSessao() -> URL {
    guard let dados = UserDefaults.standard.dictionary(forKey: "sessaoMyTube") else {
      return enderecoDaAba(abaAtual)
    }
    if let extras = dados["abasExtras"] as? [[String: String]] {
      abasExtras = extras.compactMap { item in
        guard let s = item["url"], let u = URL(string: s), hostDeDentro(u.host) else { return nil }
        let t = (item["titulo"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return AbaExtra(url: u, titulo: t.isEmpty ? tr("Vídeo") : t, web: nil)
      }
    }
    if let sec = dados["secaoAtual"] as? String, todasSecoes.contains(where: { $0.caminho == sec }) {
      abaAtual = sec
    } else {
      abaAtual = ABA_INICIAL
    }
    if let urlStr = dados["urlSecaoAtual"] as? String, let u = URL(string: urlStr), hostDeDentro(u.host) {
      return u
    }
    return enderecoDaAba(abaAtual)
  }

  @objc func fecharAbaAtual() {
    if let id = abaExtraAtivaID {
      fecharAbaExtra(id)
    } else {
      window?.performClose(nil)
    }
  }

  @objc func proximaAba() {
    guard !abasExtras.isEmpty else { return }
    if let id = abaExtraAtivaID, let idx = abasExtras.firstIndex(where: { $0.id == id }) {
      if idx + 1 < abasExtras.count { ativarAbaExtra(abasExtras[idx + 1].id) }
      else { voltarParaSecaoAtual() }
    } else {
      ativarAbaExtra(abasExtras[0].id)
    }
  }

  @objc func abaAnterior() {
    guard !abasExtras.isEmpty else { return }
    if let id = abaExtraAtivaID, let idx = abasExtras.firstIndex(where: { $0.id == id }) {
      if idx > 0 { ativarAbaExtra(abasExtras[idx - 1].id) }
      else { voltarParaSecaoAtual() }
    } else {
      ativarAbaExtra(abasExtras[abasExtras.count - 1].id)
    }
  }
  @discardableResult func criarPagina(_ caminho: String) -> WKWebView {
    if let v = paginas[caminho] { return v }
    let v = Janela.novaPagina(conteudo)
    paginas[caminho] = v
    prepararPagina(v)
    if web !== v { fundo.addSubview(web, positioned: .below, relativeTo: alca) }
    v.load(URLRequest(url: enderecoDaAba(caminho)))
    return v
  }
  // Desligado: só carrega ao clicar. Principais: as 4 primeiras abas. Todas: todas as abas visíveis.
  var modoPre: String { UserDefaults.standard.string(forKey: "preCarregar") ?? "desligado" }
  var abasParaPreCarregar: [String] {
    let visiveis = abasVisiveis.map { $0.caminho }
    switch modoPre {
    case "todas": return visiveis
    case "desligado": return [ABA_INICIAL]
    default: return visiveis.filter { Array(SECOES.prefix(4)).map { $0.caminho }.contains($0) }
    }
  }
  func comecarPreCarregamento() {
    filaPre = abasParaPreCarregar.filter { paginas[$0] == nil }
    if carregandoPre == nil { proximaPre() }
  }
  // uma de cada vez: a próxima só começa quando a anterior termina (ou depois de 15 s)
  func proximaPre() {
    while let c = filaPre.first {
      filaPre.removeFirst()
      if paginas[c] == nil {
        let v = criarPagina(c)
        carregandoPre = v
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self, weak v] in
          if let self = self, let v = v, self.carregandoPre === v { self.carregandoPre = nil; self.proximaPre() }
        }
        return
      }
    }
    carregandoPre = nil
  }
  @objc func escolherPre(_ m: NSMenuItem) {
    guard let modo = m.representedObject as? String else { return }
    UserDefaults.standard.set(modo, forKey: "preCarregar")
    // libera a memória das abas que saíram da lista (menos a que está à vista)
    let manter = Set(abasParaPreCarregar + [abaAtual, ABA_INICIAL])
    for (c, v) in paginas where !manter.contains(c) { descartarPagina(c, v) }
    comecarPreCarregamento()
  }
  func descartarPagina(_ caminho: String, _ v: WKWebView) {
    v.stopLoading()
    v.loadHTMLString("", baseURL: nil)
    v.removeFromSuperview()
    olhos[ObjectIdentifier(v)] = nil
    caidas.remove(ObjectIdentifier(v))
    paginas[caminho] = nil
  }
  // Cache LRU enxuto: mantém apenas a seção ativa + a última seção usada (+ Música se estiver tocando)
  func limparSecoesAntigas() {
    guard modoPre == "desligado" else { return }
    let manter = Set([abaAtual, ultimaSecaoUsada].compactMap { $0 })
    for (c, v) in paginas where !manter.contains(c) {
      if c == ABA_MUSICA {
        v.evaluateJavaScript("Array.from(document.querySelectorAll('audio,video')).some(m => !m.paused && !m.ended)") { [weak self, weak v] r, _ in
          guard let self = self, let v = v, self.paginas[c] === v else { return }
          if (r as? Bool) == true { return }
          let manterAgora = Set([self.abaAtual, self.ultimaSecaoUsada].compactMap { $0 })
          if !manterAgora.contains(c) && self.modoPre == "desligado" {
            self.descartarPagina(c, v)
          }
        }
      } else {
        descartarPagina(c, v)
      }
    }
  }
  func caminhoDe(_ v: WKWebView) -> String? {
    guard let u = v.url else { return nil }
    return u.path + (u.query.map { "?" + $0 } ?? "")
  }
  func pausarVideos(_ v: WKWebView) {
    v.evaluateJavaScript("(function(){var p=document.getElementById('movie_player');if(p&&p.pauseVideo)p.pauseVideo();document.querySelectorAll('video').forEach(function(x){if(!x.paused)x.pause();});})()")
  }
  required init?(coder: NSCoder) { fatalError() }

  // ---------- barra de ferramentas (o macOS 26 desenha cada grupo em vidro) ----------
  func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.navegar, .home, .flexibleSpace, .secoes, .flexibleSpace, .cinema, .busca, .tema, .conta]
  }
  func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(t) }

  func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
    switch id {
    case .navegar:
      navegar.segmentCount = 2
      navegar.trackingMode = .momentary
      navegar.segmentStyle = .separated
      navegar.setImage(NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Voltar"), forSegment: 0)
      navegar.setImage(NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Avançar"), forSegment: 1)
      navegar.setToolTip(tr("Voltar"), forSegment: 0)
      navegar.setToolTip(tr("Avançar"), forSegment: 1)
      navegar.target = self
      navegar.action = #selector(clicouNavegar(_:))
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = navegar
      item.label = tr("Navegar")
      atualizarSetas()
      return item
    case .home:
      let item = NSToolbarItem(itemIdentifier: id)
      item.label = tr("Início")
      item.toolTip = tr("Ir para a página inicial (⌘⇧H)")
      item.image = NSImage(systemSymbolName: "house", accessibilityDescription: tr("Início"))
      item.target = self
      item.action = #selector(irParaHome)
      item.isBordered = true
      botaoHome = item
      return item
    case .secoes:
      secoes.trackingMode = .selectOne
      secoes.segmentStyle = .automatic
      secoes.target = self
      secoes.action = #selector(clicouSecao(_:))
      montarAbas()
      let item = NSToolbarItem(itemIdentifier: id)
      item.view = secoes
      item.label = tr("Seções")
      return item
    case .busca:
      let item = NSSearchToolbarItem(itemIdentifier: id)
      item.searchField.placeholderString = tr("Buscar no YouTube")
      item.searchField.sendsWholeSearchString = true
      item.searchField.target = self
      item.searchField.action = #selector(buscou(_:))
      item.preferredWidthForSearchField = 260
      busca = item
      return item
    case .cinema:
      let item = NSToolbarItem(itemIdentifier: id)
      item.label = tr("Modo cinema")
      item.toolTip = tr("Modo cinema: só o vídeo na janela (⌘⇧C)")
      item.image = NSImage(systemSymbolName: "tv", accessibilityDescription: "Modo cinema")
      item.target = self
      item.action = #selector(alternarCinema)
      item.isBordered = true
      item.autovalidates = false
      botaoCinema = item
      item.isEnabled = web.url?.path == "/watch"
      return item
    case .tema:
      let item = NSToolbarItem(itemIdentifier: id)
      item.label = tr("Tema")
      item.toolTip = tr("Alternar modo claro e escuro")
      item.target = self
      item.action = #selector(alternarTema)
      item.isBordered = true
      botaoTema = item
      atualizarIconeTema()
      return item
    case .conta:
      let item = NSMenuToolbarItem(itemIdentifier: id)
      item.label = tr("Conta")
      item.showsIndicator = false
      menuConta.delegate = self
      item.menu = menuConta
      botaoConta = item
      // a última foto guardada aparece na hora; a página confirma depois
      if let d = UserDefaults.standard.data(forKey: "fotoConta"), let img = NSImage(data: d) {
        item.image = Janela.redonda(img)
      } else {
        item.image = NSImage(systemSymbolName: "person.crop.circle", accessibilityDescription: "Conta")
      }
      return item
    default:
      return nil
    }
  }

  // ---------- zoom da interface ----------
  @objc func aumentarZoom() { mudarZoom(web.pageZoom + 0.1) }
  @objc func diminuirZoom() { mudarZoom(web.pageZoom - 0.1) }
  @objc func zoomNormal() { mudarZoom(1) }
  func mudarZoom(_ z: CGFloat) {
    let novo = (min(2.0, max(0.5, z)) * 10).rounded() / 10
    for v in todasAsPaginas { v.pageZoom = novo }
    UserDefaults.standard.set(Double(novo), forKey: "zoom")
    avisarAlturaDaBarra()
  }

  // ---------- menus que mudam: conta (com os ajustes do app) e abas ----------
  func menuNeedsUpdate(_ menu: NSMenu) {
    if menu === menuConta { montarMenuConta() }
    else if menu.identifier?.rawValue == "abas" { menu.removeAllItems(); itensDeAbas().forEach(menu.addItem) }
  }
  func montarMenuConta() {
    let m = menuConta
    m.removeAllItems()
    func add(_ t: String, _ a: Selector, _ simbolo: String? = nil) {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self
      if let s = simbolo { i.image = NSImage(systemSymbolName: s, accessibilityDescription: nil) }
      m.addItem(i)
    }
    func sub(_ t: String, _ simbolo: String, _ itens: [NSMenuItem]) {
      let raiz = NSMenuItem(title: t, action: nil, keyEquivalent: "")
      raiz.image = NSImage(systemSymbolName: simbolo, accessibilityDescription: nil)
      let sm = NSMenu(title: t); itens.forEach(sm.addItem); raiz.submenu = sm
      m.addItem(raiz)
    }
    // conta do YouTube
    let titulo = NSMenuItem(title: tr("Conta do YouTube"), action: nil, keyEquivalent: ""); titulo.isEnabled = false
    m.addItem(titulo)
    add(tr("Entrar na conta do Google"), #selector(entrar), "person.badge.plus")
    add(tr("Trocar de conta"), #selector(trocarConta), "person.2")
    add(tr("Notificações"), #selector(notificacoes), "bell")
    add(tr("Configurações do YouTube"), #selector(configuracoes), "gearshape")
    add(tr("Sair da conta"), #selector(sairDaConta), "rectangle.portrait.and.arrow.right")
    m.addItem(.separator())
    // ajustes do app
    let ajustes = NSMenuItem(title: tr("Ajustes do app"), action: nil, keyEquivalent: ""); ajustes.isEnabled = false
    m.addItem(ajustes)
    sub(tr("Abas na barra"), "rectangle.split.3x1", itensDeAbas())
    let escuro = NSMenuItem(title: tr("Escuro"), action: #selector(escolherTema(_:)), keyEquivalent: ""); escuro.tag = 0
    let clarinho = NSMenuItem(title: tr("Claro"), action: #selector(escolherTema(_:)), keyEquivalent: ""); clarinho.tag = 1
    for i in [escuro, clarinho] { i.target = self; i.state = (i.tag == 1) == claro ? .on : .off }
    sub(tr("Tema"), "circle.lefthalf.filled", [escuro, clarinho])
    let auto = NSMenuItem(title: tr("Automático (do Mac)"), action: #selector(escolherIdioma(_:)), keyEquivalent: "")
    auto.representedObject = "auto"
    let idiomas = [auto, .separator()] + Idioma.allCases.map { i -> NSMenuItem in
      let item = NSMenuItem(title: i.nome, action: #selector(escolherIdioma(_:)), keyEquivalent: "")
      item.representedObject = i.rawValue
      return item
    }
    for i in idiomas where !i.isSeparatorItem {
      i.target = self
      i.state = (i.representedObject as? String) == escolhaDeIdioma ? .on : .off
    }
    sub(tr("Idioma"), "globe", idiomas)
    let rec = NSMenuItem(title: tr("Recomendações ao lado dos comentários"), action: #selector(alternarRecomendacoes), keyEquivalent: "")
    rec.target = self; rec.state = semRecomendacoes ? .off : .on
    rec.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: nil)
    m.addItem(rec)
    let zoom = NSMenuItem(title: String(format: tr("Tamanho: %d%%"), Int((web.pageZoom * 100).rounded())), action: nil, keyEquivalent: ""); zoom.isEnabled = false
    let mais = NSMenuItem(title: tr("Aumentar"), action: #selector(aumentarZoom), keyEquivalent: "")
    let menos = NSMenuItem(title: tr("Diminuir"), action: #selector(diminuirZoom), keyEquivalent: "")
    let normal = NSMenuItem(title: tr("Tamanho normal"), action: #selector(zoomNormal), keyEquivalent: "")
    for i in [mais, menos, normal] { i.target = self }
    sub(tr("Tamanho da interface"), "textformat.size", [zoom, .separator(), mais, menos, normal])
    let principais = SECOES.prefix(4).map { tr($0.nome) }
    let pre: [(String, String)] = [("desligado", tr("Desligado (carrega ao clicar)")),
                                   ("principais", tr("Principais") + " (" + principais.dropLast().joined(separator: ", ") + " " + tr("e") + " " + principais.last! + ")"),
                                   ("todas", tr("Todas as abas"))]
    let itensPre = pre.map { (modo, nome) -> NSMenuItem in
      let i = NSMenuItem(title: nome, action: #selector(escolherPre(_:)), keyEquivalent: "")
      i.target = self; i.representedObject = modo; i.state = modoPre == modo ? .on : .off
      return i
    }
    let nota = NSMenuItem(title: tr("Cada aba carregada usa uns 400 a 650 MB de memória"), action: nil, keyEquivalent: "")
    nota.isEnabled = false
    sub(tr("Pré-carregar abas"), "bolt.horizontal", itensPre + [.separator(), nota])
    let opcoesCongelar: [(Int, String)] = [(0, tr("Desligado")),
                                           (5, tr("5 minutos")),
                                           (15, tr("15 minutos")),
                                           (30, tr("30 minutos"))]
    let itensCongelar = opcoesCongelar.map { (mins, nome) -> NSMenuItem in
      let i = NSMenuItem(title: nome, action: #selector(escolherCongelar(_:)), keyEquivalent: "")
      i.target = self; i.tag = mins; i.state = minutosCongelar == mins ? .on : .off
      return i
    }
    sub(tr("Congelar abas inativas"), "snowflake", itensCongelar)
  }
  // coluna "A seguir" na página do vídeo: dá pra esconder e ficar só com o player e os comentários
  var semRecomendacoes: Bool { UserDefaults.standard.bool(forKey: "semRecomendacoes") }
  @objc func alternarRecomendacoes() {
    let sem = !semRecomendacoes
    UserDefaults.standard.set(sem, forKey: "semRecomendacoes")
    Janela.porScript(conteudo, claro: claro)
    for v in todasAsPaginas { v.evaluateJavaScript("window.telaRecomendacoes && window.telaRecomendacoes(\(!sem))") }
  }
  // ---------- idioma ----------
  @objc func escolherIdioma(_ m: NSMenuItem) {
    guard let escolha = m.representedObject as? String, escolha != escolhaDeIdioma else { return }
    if escolha == "auto" {
      UserDefaults.standard.removeObject(forKey: "idioma")
      UserDefaults.standard.removeObject(forKey: "AppleLanguages")
    } else {
      UserDefaults.standard.set(escolha, forKey: "idioma")
      // os textos do próprio macOS (menu Janela, painel Sobre) seguem na próxima abertura do app
      UserDefaults.standard.set([escolha == "pt" ? "pt-BR" : escolha], forKey: "AppleLanguages")
    }
    aplicarIdioma()
  }
  // O YouTube guarda o idioma da interface dele no cookie PREF (hl=...). Com um idioma escolhido na mão,
  // o MyTube grava o mesmo ali, pra os botões e rótulos do YouTube e do YouTube Music seguirem o app.
  // No Automático, tira o hl: o YouTube volta a seguir o idioma do Mac ou o da conta.
  // O texto que as pessoas escrevem (descrição, comentários) continua como foi escrito.
  func codigoDoYouTube() -> String? {
    guard let escolhido = Idioma(rawValue: escolhaDeIdioma) else { return nil }
    switch escolhido {
    case .pt: return "pt"
    case .en: return Locale.current.region?.identifier == "GB" ? "en-GB" : "en"
    case .es: return Locale.current.region?.identifier == "ES" ? "es" : "es-419"
    }
  }
  func avisarIdiomaAoYouTube(_ depois: @escaping () -> Void) {
    let loja = WKWebsiteDataStore.default().httpCookieStore
    loja.getAllCookies { [weak self] cookies in
      guard let self = self else { return }
      let atual = cookies.first { $0.name == "PREF" && $0.domain.hasSuffix("youtube.com") }
      var partes = (atual?.value ?? "").split(separator: "&").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("hl=") }
      if let hl = self.codigoDoYouTube() { partes.append("hl=" + hl) }
      let valor = partes.joined(separator: "&")
      if (atual?.value ?? "") == valor { DispatchQueue.main.async(execute: depois); return }
      guard let novo = HTTPCookie(properties: [
        .domain: ".youtube.com", .path: "/", .name: "PREF", .value: valor, .secure: "TRUE",
        .expires: Date(timeIntervalSinceNow: 60 * 60 * 24 * 365 * 2),
      ]) else { DispatchQueue.main.async(execute: depois); return }
      loja.setCookie(novo) { DispatchQueue.main.async(execute: depois) }
    }
  }
  func aplicarIdioma() {
    Janela.porScript(conteudo, claro: claro)
    let js = "window.telaIdioma && window.telaIdioma(\(textoDaPaginaJSON()))"
    for v in todasAsPaginas { v.evaluateJavaScript(js) }
    montarAbas()
    atualizarBarraAbas()
    navegar.setToolTip(tr("Voltar"), forSegment: 0)
    navegar.setToolTip(tr("Avançar"), forSegment: 1)
    botaoHome?.label = tr("Início")
    botaoHome?.toolTip = tr("Ir para a página inicial (⌘⇧H)")
    busca?.searchField.placeholderString = tr("Buscar no YouTube")
    botaoCinema?.label = tr("Modo cinema")
    botaoCinema?.toolTip = tr("Modo cinema: só o vídeo na janela (⌘⇧C)")
    botaoTema?.label = tr("Tema")
    botaoTema?.toolTip = tr("Alternar modo claro e escuro")
    botaoConta?.label = tr("Conta")
    (NSApp.delegate as? Delegado)?.montarMenu()
    avisarIdiomaAoYouTube { [weak self] in
      guard let self = self else { return }
      // a aba Música só recarrega se estiver à vista, pra não cortar a música tocando por trás
      for (c, v) in self.paginas where c != ABA_MUSICA || v === self.web { v.reload() }
    }
  }
  @objc func escolherTema(_ m: NSMenuItem) { if (m.tag == 1) != claro { alternarTema() } }

  // ---------- foto da conta no botão do canto ----------
  static func redonda(_ img: NSImage, lado: CGFloat = 22) -> NSImage {
    let r = NSImage(size: NSSize(width: lado, height: lado), flipped: false) { ret in
      NSBezierPath(ovalIn: ret).addClip()
      img.draw(in: ret, from: .zero, operation: .sourceOver, fraction: 1)
      return true
    }
    r.isTemplate = false
    return r
  }
  // a foto vem da própria página: os dados do botão de conta do cabeçalho do YouTube (escondido no app)
  func atualizarFotoConta() {
    let js = """
      (function(){var r=document.querySelector('ytd-topbar-menu-button-renderer');var t=r&&r.data&&r.data.avatar&&r.data.avatar.thumbnails;
      if(t&&t.length)return t[t.length-1].url;var i=document.querySelector('#avatar-btn img');if(i&&i.src)return i.src;
      return document.querySelector('ytd-masthead a[href*="ServiceLogin"], #buttons a[href*="ServiceLogin"]')?'SAIU':'';})()
      """
    web.evaluateJavaScript(js) { [weak self] r, _ in
      guard let self = self, var url = r as? String, !url.isEmpty else { return }
      if url == "SAIU" {   // sem conta: volta o ícone padrão
        self.fotoContaURL = ""
        UserDefaults.standard.removeObject(forKey: "fotoConta")
        self.botaoConta?.image = NSImage(systemSymbolName: "person.crop.circle", accessibilityDescription: "Conta")
        return
      }
      if url.hasPrefix("//") { url = "https:" + url }
      guard url != self.fotoContaURL, let u = URL(string: url) else { return }
      // a foto só fica marcada como baixada depois que chega: se a rede falhar, a próxima página tenta de novo
      URLSession.shared.dataTask(with: u) { [weak self] d, resp, _ in
        guard let d = d, (resp as? HTTPURLResponse)?.statusCode == 200, let img = NSImage(data: d) else { return }
        DispatchQueue.main.async {
          guard let self = self else { return }
          self.fotoContaURL = url
          self.botaoConta?.image = Janela.redonda(img)
          UserDefaults.standard.set(d, forKey: "fotoConta")
        }
      }.resume()
    }
  }

  // ---------- modo cinema: só o vídeo na janela ----------
  @objc func alternarCinema() { cinema ? sairCinema() : entrarCinema() }
  func entrarCinema() {
    guard web.url?.path == "/watch", let w = window else { return }
    let pagina = web
    pagina.evaluateJavaScript("window.telaCinema ? window.telaCinema(true) : false") { [weak self] r, _ in
      guard let self = self, (r as? Bool) == true else { return }
      // trocou de aba enquanto a página respondia: desfaz lá e não esconde a barra na aba nova
      guard pagina === self.web else { pagina.evaluateJavaScript("window.telaCinema && window.telaCinema(false)"); return }
      self.cinema = true
      w.toolbar?.isVisible = false
      self.posicionarAlca()
      self.avisarAlturaDaBarra(forcar: true)
      w.makeFirstResponder(self.web)
    }
  }
  func sairCinema() {
    cinema = false
    window?.toolbar?.isVisible = true
    posicionarAlca()
    botoesDaJanela(ver: true)
    web.evaluateJavaScript("window.telaCinema && window.telaCinema(false)")
    avisarAlturaDaBarra(forcar: true)
  }
  func posicionarAlca() {
    guard let w = window, let v = w.contentView else { return }
    let barra = max(0, w.frame.height - w.contentLayoutRect.height)
    let altura = cinema ? 38 : max(38, barra)
    alca.frame = NSRect(x: 0, y: v.bounds.height - altura, width: v.bounds.width, height: altura)
    alca.autoresizingMask = [.width, .minYMargin]
    posicionarBarraAbas()
  }
  func botoesDaJanela(ver: Bool) {
    for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let v = window?.standardWindowButton(b) else { continue }
      NSAnimationContext.runAnimationGroup { c in c.duration = 0.3; v.animator().alphaValue = ver ? 1 : 0 }
    }
  }
  // avisos da página (tela.js): sair do cinema, tela cheia, mostrar/esconder controles
  func recebeu(_ corpo: Any, de origem: WKWebView?) {
    guard origem == nil || origem === web else { return }
    guard let d = corpo as? [String: Any], let acao = d["acao"] as? String else { return }
    switch acao {
    case "sairCinema": if cinema { sairCinema() }
    case "telaCheia": window?.toggleFullScreen(nil)
    case "controles": if cinema { botoesDaJanela(ver: (d["ver"] as? Bool) ?? true) }
    case "novaAba":
      if let s = d["url"] as? String, let u = URL(string: s), hostDeDentro(u.host) {
        abrirEmNovaAba(u, titulo: (d["titulo"] as? String) ?? "", emFoco: (d["foco"] as? Bool) ?? false)
      }
    case "linkContexto":
      linkContextoURL = (d["url"] as? String) ?? ""
      linkContextoTitulo = (d["titulo"] as? String) ?? ""
    default: break
    }
  }

  // ---------- tema claro / escuro ----------
  @objc func alternarTema() {
    let novo = !claro
    UserDefaults.standard.set(novo, forKey: "temaClaro")
    Janela.porScript(conteudo, claro: novo)
    for v in todasAsPaginas { v.evaluateJavaScript("window.telaTema && window.telaTema(\(novo))") }
    aplicarTemaNaJanela()
    atualizarIconeTema()
    atualizarBarraAbas()
  }
  var corDeFundo: NSColor { claro ? NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1) : NSColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1) }
  func aplicarTemaNaJanela() {
    let escura = !claro || (abaExtraAtivaID == nil && abaAtual == ABA_MUSICA)
    window?.appearance = NSAppearance(named: escura ? .darkAqua : .aqua)
    window?.backgroundColor = (abaExtraAtivaID == nil && abaAtual == ABA_MUSICA) ? .black : corDeFundo
    for v in todasAsPaginas {
      v.underPageBackgroundColor = corDeFundo
      v.appearance = aparenciaDaPagina(v)
    }
  }
  // Cada página tem o tema preso: a do Music sempre escura, as do YouTube no tema escolhido.
  // Sem isso, as páginas herdavam o escuro da janela quando a aba Música ficava à vista, e alguns textos
  // do YouTube (nome do canal, botão "Inscrito") ficavam com a cor clara do tema escuro no tema claro.
  func aparenciaDaPagina(_ v: WKWebView) -> NSAppearance? {
    NSAppearance(named: (paginaDaMusica(v) || !claro) ? .darkAqua : .aqua)
  }
  func atualizarIconeTema() {
    // mostra o que o clique vai fazer: lua no claro (vai pro escuro), sol no escuro (vai pro claro)
    botaoTema?.image = NSImage(systemSymbolName: claro ? "moon.fill" : "sun.max.fill", accessibilityDescription: "Tema")
  }

  func atualizarSetas() {
    navegar.setEnabled(web.canGoBack, forSegment: 0)
    navegar.setEnabled(web.canGoForward, forSegment: 1)
  }

  func marcarSecao() {
    guard let u = web.url else { return }
    botaoCinema?.isEnabled = u.path == "/watch"
    if cinema && u.path != "/watch" { sairCinema() }
    secoes.selectedSegment = abaExtraAtivaID == nil ? (abasVisiveis.firstIndex(where: { $0.caminho == abaAtual }) ?? -1) : -1
  }

  // ---------- ações ----------
  @objc func irParaHome() { navegarAba(ABA_INICIAL) }
  @objc func clicouNavegar(_ s: NSSegmentedControl) { s.selectedSegment == 0 ? voltar() : avancar() }
  @objc func voltar() { web.goBack() }
  @objc func avancar() { web.goForward() }
  @objc func recarregar() { web.reload() }
  @objc func clicouSecao(_ s: NSSegmentedControl) {
    let abas = abasVisiveis
    guard abas.indices.contains(s.selectedSegment) else { return }
    navegarAba(abas[s.selectedSegment].caminho)
  }
  // menu Visualizar: o número segue a lista completa (⌘1 Inscrições, ⌘2 Assistir mais tarde...)
  @objc func irParaSecao(_ m: NSMenuItem) {
    guard SECOES.indices.contains(m.tag) else { return }
    navegarAba(SECOES[m.tag].caminho)
  }
  // cada aba tem a própria página: trocar de aba só mostra a página dela (já carregada, se pré-carregada).
  // Clicar na aba em que já está volta pra página inicial dela, por dentro do site (telaNavegar no tela.js).
  func navegarAba(_ caminho: String) {
    if cinema { sairCinema() }
    if abaExtraAtivaID == nil && caminho == abaAtual { voltarAoInicioDaAba(web, caminho); return }
    if let idAnt = abaExtraAtivaID, let ant = abasExtras.first(where: { $0.id == idAnt }) {
      ant.ultimaAtividade = Date()
    }
    abaExtraAtivaID = nil
    if caminho != abaAtual { ultimaSecaoUsada = abaAtual }
    let v = paginas[caminho] ?? criarPagina(caminho)
    if caidas.remove(ObjectIdentifier(v)) != nil { v.reload() }
    abaAtual = caminho
    web = v
    atualizarBarraAbas()
    mostrar(v)
    aplicarTemaNaJanela()
    atualizarSetas()
    marcarSecao()
    avisarAlturaDaBarra(forcar: true, em: v)
    window?.makeFirstResponder(v)
    limparSecoesAntigas()
    salvarSessao()
  }
  func voltarAoInicioDaAba(_ v: WKWebView, _ caminho: String) {
    guard let host = v.url?.host?.lowercased(), host == "youtube.com" || host.hasSuffix(".youtube.com") else {
      v.load(URLRequest(url: enderecoDaAba(caminho))); return
    }
    v.callAsyncJavaScript("return window.telaNavegar ? await window.telaNavegar(c) : false",
                          arguments: ["c": caminho], in: nil, in: .page) { [weak v] r in
      if case .success(let ok) = r, (ok as? Bool) == true { return }
      v?.load(URLRequest(url: enderecoDaAba(caminho)))
    }
  }

  // ---------- abas na barra: Inscrições sempre; as outras dá pra esconder, reordenar e adicionar playlists ----------
  var playlistsPersonalizadas: [PlaylistPersonalizada] {
    guard let arr = UserDefaults.standard.array(forKey: "playlistsBarra") as? [[String: String]] else { return [] }
    return arr.compactMap { d in
      guard let nome = d["nome"], let caminho = d["caminho"], !nome.isEmpty, !caminho.isEmpty else { return nil }
      return PlaylistPersonalizada(nome: nome, caminho: caminho)
    }
  }
  func salvarPlaylistsPersonalizadas(_ lista: [PlaylistPersonalizada]) {
    UserDefaults.standard.set(lista.map { $0.dict }, forKey: "playlistsBarra")
  }
  func ehPlaylistPersonalizada(_ caminho: String) -> Bool {
    playlistsPersonalizadas.contains { $0.caminho == caminho }
  }
  var ordemAbas: [String] { UserDefaults.standard.stringArray(forKey: "ordemAbas") ?? [] }
  func salvarOrdemAbas(_ ordem: [String]) { UserDefaults.standard.set(ordem, forKey: "ordemAbas") }

  var todasSecoes: [Secao] {
    let base = SECOES + playlistsPersonalizadas.map { Secao(nome: $0.nome, simbolo: "music.note.list", caminho: $0.caminho) }
    let ordem = ordemAbas
    if ordem.isEmpty { return base }
    var mapa = Dictionary(uniqueKeysWithValues: base.map { ($0.caminho, $0) })
    var resultado: [Secao] = []
    for c in ordem {
      if let s = mapa.removeValue(forKey: c) { resultado.append(s) }
    }
    for s in base where mapa[s.caminho] != nil { resultado.append(s) }
    return resultado
  }

  var abasOcultas: [String] { UserDefaults.standard.stringArray(forKey: "abasOcultas") ?? [] }
  var abasVisiveis: [Secao] { todasSecoes.filter { $0.caminho == ABA_INICIAL || !abasOcultas.contains($0.caminho) } }

  func nomeDaSecao(_ s: Secao) -> String { ehPlaylistPersonalizada(s.caminho) ? s.nome : tr(s.nome) }

  func montarAbas() {
    let abas = abasVisiveis
    secoes.segmentCount = abas.count
    for (i, s) in abas.enumerated() {
      let nome = nomeDaSecao(s)
      secoes.setLabel(nome, forSegment: i)
      secoes.setToolTip(nome, forSegment: i)
      secoes.setWidth(0, forSegment: i)
    }
    secoes.invalidateIntrinsicContentSize()
    secoes.sizeToFit()
    marcarSecao()
  }
  func definirVisibilidadeAba(_ caminho: String, visivel: Bool) {
    guard caminho != ABA_INICIAL else { return }
    var ocultas = abasOcultas
    if visivel {
      ocultas.removeAll { $0 == caminho }
    } else if !ocultas.contains(caminho) {
      ocultas.append(caminho)
    }
    UserDefaults.standard.set(ocultas, forKey: "abasOcultas")
    if ocultas.contains(abaAtual) && abaExtraAtivaID == nil { navegarAba(ABA_INICIAL) }
    montarAbas()
    if comecouPre { comecarPreCarregamento() }
  }
  @objc func alternarAba(_ m: NSMenuItem) {
    guard let caminho = m.representedObject as? String else { return }
    definirVisibilidadeAba(caminho, visivel: abasOcultas.contains(caminho))
  }
  func moverAba(de origem: Int, para destino: Int) {
    var itens = todasSecoes.map { $0.caminho }
    guard itens.indices.contains(origem), itens.indices.contains(destino), origem != destino else { return }
    let item = itens.remove(at: origem)
    itens.insert(item, at: destino)
    salvarOrdemAbas(itens)
    montarAbas()
  }
  func removerPlaylistPersonalizada(_ caminho: String) {
    let novas = playlistsPersonalizadas.filter { $0.caminho != caminho }
    salvarPlaylistsPersonalizadas(novas)
    var ordem = ordemAbas; ordem.removeAll { $0 == caminho }; salvarOrdemAbas(ordem)
    var ocultas = abasOcultas; ocultas.removeAll { $0 == caminho }; UserDefaults.standard.set(ocultas, forKey: "abasOcultas")
    if let v = paginas[caminho] { descartarPagina(caminho, v) }
    if abaAtual == caminho && abaExtraAtivaID == nil { navegarAba(ABA_INICIAL) }
    montarAbas()
  }
  func restaurarBarraPadrao() {
    UserDefaults.standard.removeObject(forKey: "ordemAbas")
    UserDefaults.standard.removeObject(forKey: "abasOcultas")
    montarAbas()
  }
  func extrairCaminhoPlaylist(_ entrada: String) -> String? {
    let bruto = entrada.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !bruto.isEmpty else { return nil }
    var listID: String? = nil
    if let comps = URLComponents(string: bruto),
       let q = comps.queryItems?.first(where: { $0.name == "list" })?.value, !q.isEmpty {
      listID = q
    } else if bruto.range(of: #"^[A-Za-z0-9_-]{2,}$"#, options: .regularExpression) != nil {
      listID = bruto
    }
    guard let id = listID,
          id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
    return "/playlist?list=" + id
  }
  @objc func abrirOrganizadorBarra() {
    if painelBarra == nil { painelBarra = PainelBarra(dono: self) }
    painelBarra?.recarregar()
    painelBarra?.showWindow(nil)
    painelBarra?.window?.makeKeyAndOrderFront(nil)
  }
  @objc func menuAdicionarPlaylist() {
    abrirDialogoAdicionarPlaylist(aoConcluir: nil)
  }
  func buscarPlaylistsDaConta(_ pronto: @escaping ([(id: String, nome: String)]) -> Void) {
    // prefere uma página do www.youtube.com (não o Music) para rodar o fetch autenticado
    let paginaYT: WKWebView? = {
      if let h = web.url?.host?.lowercased(), h == "www.youtube.com" || h == "youtube.com" { return web }
      if let p = paginas["/feed/playlists"] { return p }
      if let p = paginas[ABA_INICIAL] { return p }
      return paginas.values.first { ($0.url?.host?.lowercased() ?? "") == "www.youtube.com" }
    }()
    guard let alvo = paginaYT else { pronto([]); return }
    alvo.callAsyncJavaScript("return window.telaListarPlaylists ? await window.telaListarPlaylists() : []",
                             arguments: [:], in: nil, in: .page) { r in
      DispatchQueue.main.async {
        guard case .success(let val) = r, let arr = val as? [[String: Any]] else { pronto([]); return }
        let lista = arr.compactMap { d -> (id: String, nome: String)? in
          guard let id = d["id"] as? String, let nome = d["nome"] as? String, !id.isEmpty, !nome.isEmpty else { return nil }
          return (id: id, nome: nome)
        }
        pronto(lista)
      }
    }
  }
  func abrirDialogoAdicionarPlaylist(aoConcluir: (() -> Void)?) {
    if painelPlaylists == nil { painelPlaylists = PainelPlaylists(dono: self) }
    painelPlaylists?.abrir(aoSalvar: aoConcluir)
  }
  func abrirDialogoPlaylistManual(aoConcluir: (() -> Void)?) {
    let alerta = NSAlert()
    alerta.messageText = tr("Adicionar playlist à barra…")
    alerta.informativeText = tr("Link ou ID da playlist do YouTube")
    alerta.addButton(withTitle: tr("Adicionar"))
    alerta.addButton(withTitle: tr("Cancelar"))

    let caixa = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 74))
    let lNome = NSTextField(labelWithString: tr("Nome na barra"))
    lNome.frame = NSRect(x: 0, y: 54, width: 320, height: 16)
    let cNome = NSTextField(frame: NSRect(x: 0, y: 30, width: 320, height: 22))
    cNome.placeholderString = tr("Ex.: Estudos")
    let cURL = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 22))
    cURL.placeholderString = tr("Ex.: https://www.youtube.com/playlist?list=PL...")

    if let u = web.url, u.path == "/playlist",
       let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "list" })?.value {
      cURL.stringValue = u.absoluteString
      var t = (web.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      for s in [" - YouTube", " - YouTube Music"] where t.hasSuffix(s) { t = String(t.dropLast(s.count)) }
      if !t.isEmpty && q != "WL" { cNome.stringValue = t }
    }
    caixa.addSubview(lNome); caixa.addSubview(cNome); caixa.addSubview(cURL)
    alerta.accessoryView = caixa
    alerta.window.initialFirstResponder = cNome.stringValue.isEmpty ? cNome : cURL

    guard alerta.runModal() == .alertFirstButtonReturn else { return }
    let nome = cNome.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !nome.isEmpty, let caminho = extrairCaminhoPlaylist(cURL.stringValue) else {
      let erro = NSAlert()
      erro.alertStyle = .warning
      erro.messageText = tr("Link ou ID de playlist inválido.")
      erro.runModal()
      return
    }
    if todasSecoes.contains(where: { $0.caminho == caminho }) {
      let aviso = NSAlert()
      aviso.messageText = tr("Essa playlist já está na barra.")
      aviso.runModal()
      return
    }
    var lista = playlistsPersonalizadas
    lista.append(PlaylistPersonalizada(nome: nome, caminho: caminho))
    salvarPlaylistsPersonalizadas(lista)
    if !ordemAbas.isEmpty {
      var o = ordemAbas
      o.append(caminho)
      salvarOrdemAbas(o)
    }
    montarAbas()
    aoConcluir?()
  }
  func itensDeAbas() -> [NSMenuItem] {
    let itens = todasSecoes.map { s -> NSMenuItem in
      let i = NSMenuItem(title: nomeDaSecao(s), action: #selector(alternarAba(_:)), keyEquivalent: "")
      i.target = self
      i.representedObject = s.caminho
      i.image = NSImage(systemSymbolName: s.simbolo, accessibilityDescription: nil)
      let fixa = s.caminho == ABA_INICIAL
      i.state = fixa || !abasOcultas.contains(s.caminho) ? .on : .off
      if fixa { i.action = nil; i.toolTip = tr("Inscrições fica sempre na barra") }
      return i
    }
    let add = NSMenuItem(title: tr("Adicionar playlist à barra…"), action: #selector(menuAdicionarPlaylist), keyEquivalent: "")
    add.target = self
    add.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: nil)
    let org = NSMenuItem(title: tr("Organizar barra…"), action: #selector(abrirOrganizadorBarra), keyEquivalent: "")
    org.target = self
    org.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: nil)
    return itens + [.separator(), add, org]
  }
  // o menu Visualizar > Abas na Barra é montado na hora de abrir, pra mostrar o estado atual
  func menuDeAbas() -> NSMenu {
    let m = NSMenu(title: tr("Abas na Barra"))
    m.identifier = NSUserInterfaceItemIdentifier("abas")
    m.delegate = self
    return m
  }
  func abrir(_ endereco: String) {
    if let u = URL(string: endereco) { web.load(URLRequest(url: u)) }
  }
  @objc func buscou(_ campo: NSSearchField) {
    let t = campo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, let q = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return }
    let termo = q.replacingOccurrences(of: "&", with: "%26").replacingOccurrences(of: "+", with: "%2B")
    abrir(abaAtual == ABA_MUSICA ? ABA_MUSICA + "search?q=" + termo : SITE + "/results?search_query=" + termo)
    window?.makeFirstResponder(web)
  }
  @objc func focarBusca() {
    guard let b = busca else { return }
    b.beginSearchInteraction()
  }
  @objc func entrar() { abrir("https://accounts.google.com/ServiceLogin?service=youtube&continue=" + "https://www.youtube.com/signin?action_handle_signin=true&next=%2Ffeed%2Fsubscriptions".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!) }
  @objc func trocarConta() { abrir(SITE + "/channel_switcher") }
  @objc func notificacoes() { web.evaluateJavaScript("document.querySelector('ytd-notification-topbar-button-renderer button, #notification-button button')?.click()") }
  @objc func configuracoes() { abrir(SITE + "/account") }
  @objc func sairDaConta() { abrir(SITE + "/logout") }

  // ---------- altura da barra pro CSS ----------
  var ultimoAviso = ""
  // forcar: página nova (não tem o estilo ainda). Sem forçar, só manda se o valor mudou:
  // redimensionar a janela chama isso a cada pixel e cada chamada atravessa pro processo da página
  func avisarAlturaDaBarra(forcar: Bool = false, em so: WKWebView? = nil) {
    guard let w = window else { return }
    let altura = barraAbasVisivel ? 0 : max(0, w.frame.height - w.contentLayoutRect.height) / max(0.3, web.pageZoom)
    // colunas da grade pela largura: cartão de pelo menos 380 px, 40 px de vão, 56 px de margem de cada lado,
    // de 1 a 6 colunas. Com zoom, a conta é em px da página.
    let largura = web.bounds.width / max(0.3, web.pageZoom)
    let colunas = min(6, max(1, Int((largura - 112 + 40) / (380 + 40))))
    let aviso = "\(Int(altura.rounded()))/\(colunas)"
    if !forcar && aviso == ultimoAviso { return }
    if so == nil { ultimoAviso = aviso }
    let js = """
      (function(){var s=document.getElementById('tela-topo');if(!s){s=document.createElement('style');s.id='tela-topo';(document.head||document.documentElement).appendChild(s);}
      s.textContent=':root{--tela-topo:\(Int(altura.rounded()))px !important;--tela-colunas:\(colunas) !important}';})()
      """
    if let v = so { v.evaluateJavaScript(js) } else { for v in todasAsPaginas { v.evaluateJavaScript(js) } }
  }
  func windowDidResize(_ n: Notification) { avisarAlturaDaBarra(); posicionarAlca() }
  func windowDidEnterFullScreen(_ n: Notification) { avisarAlturaDaBarra(); posicionarAlca() }
  func windowDidExitFullScreen(_ n: Notification) { avisarAlturaDaBarra(); posicionarAlca() }

  // ---------- navegação ----------
  func webView(_ w: WKWebView, didCommit n: WKNavigation!) { avisarAlturaDaBarra(forcar: true, em: w) }
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
    avisarAlturaDaBarra(forcar: true, em: w)
    if let aba = abasExtras.first(where: { $0.web === w }) {
      if aba.tocarAoCarregar {
        aba.tocarAoCarregar = false
        if w === web { tocarVideo(w) }
      }
      if w !== web { pausarVideos(w) }
    }
    if w === web {
      marcarSecao()
      salvarSessao()
      for t in [1.5, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.atualizarFotoConta() } }
    }
    // Seção inicial terminou: começa a carregar as outras abas por trás (se pré-carregamento ligado)
    if !comecouPre && w === paginas[abaAtual] { comecouPre = true; comecarPreCarregamento() }
    else if w === carregandoPre { proximaPre() }
  }

  func webView(_ w: WKWebView, decidePolicyFor acao: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let u = acao.request.url, acao.targetFrame?.isMainFrame ?? true else { decisionHandler(.allow); return }
    if u.scheme == "about" || u.scheme == "blob" || u.scheme == "data" { decisionHandler(.allow); return }
    // link de fora que passa pelo /redirect do YouTube: abre o destino direto no navegador
    if hostDeDentro(u.host), u.path == "/redirect",
       let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value,
       let fora = URL(string: q) {
      abrirForaDoApp(fora); decisionHandler(.cancel); return
    }
    // Shorts abre como vídeo normal
    if hostDeDentro(u.host), u.path.hasPrefix("/shorts/") {
      let id = u.path.dropFirst("/shorts/".count).split(separator: "/").first.map(String.init) ?? ""
      let valido = !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
      decisionHandler(.cancel)
      w.load(URLRequest(url: URL(string: SITE + (valido ? "/watch?v=" + id : ABA_INICIAL))!))
      return
    }
    if !hostDeDentro(u.host), u.scheme == "http" || u.scheme == "https" {
      abrirForaDoApp(u); decisionHandler(.cancel); return
    }
    if hostDeDentro(u.host), acao.navigationType == .linkActivated,
       (acao.modifierFlags.contains(.command) || acao.buttonNumber == 1) {
      decisionHandler(.cancel)
      abrirEmNovaAba(u, emFoco: false)
      return
    }
    decisionHandler(.allow)
  }

  // janelas novas (target=_blank): YouTube e Google abrem em nova aba de vídeo, o resto vai pro navegador
  func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for acao: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if let u = acao.request.url {
      if hostDeDentro(u.host) { abrirEmNovaAba(u, emFoco: true) } else { abrirForaDoApp(u) }
    }
    return nil
  }

  // O macOS fecha o processo das páginas de trás quando falta memória (com pré-carregamento, cada aba pesa
  // centenas de MB). Recarregar todas na hora trazia a falta de memória de volta: só a da vista recarrega já.
  func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
    if w === web { w.reload() } else { caidas.insert(ObjectIdentifier(w)) }
  }

  // ---------- modo de teste: só liga com YT_DEPURAR=<pasta> no ambiente ----------
  // <pasta>/comando.js é rodado na página e a resposta vai pra resultado.txt;
  // <pasta>/foto (arquivo vazio) vira foto.png da página; <pasta>/ir.txt abre o endereço dentro.
  var relogio: Timer?
  func ligarDepuracao() {
    guard let p = ProcessInfo.processInfo.environment["YT_DEPURAR"] else { return }
    let pasta = URL(fileURLWithPath: p)
    let fm = FileManager.default
    relogio = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      guard let self = self else { return }
      let ir = pasta.appendingPathComponent("ir.txt")
      if let s = try? String(contentsOf: ir, encoding: .utf8) {
        try? fm.removeItem(at: ir); self.abrir(s.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      // aba.txt: troca de aba como um clique na barra; estado: lista as páginas abertas em estado.txt
      let aba = pasta.appendingPathComponent("aba.txt")
      if let c = try? String(contentsOf: aba, encoding: .utf8) {
        try? fm.removeItem(at: aba); self.navegarAba(c.trimmingCharacters(in: .whitespacesAndNewlines))
      }
      let est = pasta.appendingPathComponent("estado")
      if fm.fileExists(atPath: est.path) {
        try? fm.removeItem(at: est)
        let linhas = self.paginas.map { c, v in "\(c) | carregando=\(v.isLoading) | url=\(v.url?.absoluteString ?? "-") | vista=\(v === self.web) | tema=\(v.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? "escuro" : "claro")" }
        let frente = self.fundo.subviews.last(where: { $0 is WKWebView }) as? WKWebView
        let nomeFrente = self.paginas.first(where: { $0.value === frente })?.key ?? "?"
        let texto = "abaAtual=\(self.abaAtual) frente=\(nomeFrente) modo=\(self.modoPre) fila=\(self.filaPre)\n" + linhas.sorted().joined(separator: "\n")
        try? texto.write(to: pasta.appendingPathComponent("estado.txt"), atomically: true, encoding: .utf8)
      }
      let cmd = pasta.appendingPathComponent("comando.js")
      if let js = try? String(contentsOf: cmd, encoding: .utf8) {
        try? fm.removeItem(at: cmd)
        self.web.evaluateJavaScript(js) { r, e in
          let texto = e.map { "ERRO: \($0)" } ?? "\(r ?? "nil")"
          try? texto.write(to: pasta.appendingPathComponent("resultado.txt"), atomically: true, encoding: .utf8)
        }
      }
      let pedido = pasta.appendingPathComponent("foto")
      if fm.fileExists(atPath: pedido.path) {
        try? fm.removeItem(at: pedido)
        self.web.takeSnapshot(with: nil) { img, _ in
          guard let img = img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                let png = rep.representation(using: .png, properties: [:]) else { return }
          try? png.write(to: pasta.appendingPathComponent("foto.png"))
        }
      }
    }
  }
}

final class Delegado: NSObject, NSApplicationDelegate {
  var janela: Janela!

  func applicationDidFinishLaunching(_ n: Notification) {
    janela = Janela()
    montarMenu()
    janela.showWindow(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
  func applicationWillTerminate(_ n: Notification) { janela?.salvarSessao() }
  func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows { janela.showWindow(nil) }
    return true
  }

  func montarMenu() {
    let barra = NSMenu()
    func menu(_ titulo: String, _ itens: [NSMenuItem]) {
      let raiz = NSMenuItem(); let m = NSMenu(title: tr(titulo))
      itens.forEach { m.addItem($0) }
      raiz.submenu = m; barra.addItem(raiz)
    }
    func item(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, alvo: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
      let i = NSMenuItem(title: tr(t.trimmingCharacters(in: .whitespaces)), action: a, keyEquivalent: k)
      i.keyEquivalentModifierMask = mods; i.target = alvo; i.tag = tag
      return i
    }
    menu("MyTube", [
      item("Sobre o MyTube", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
      .separator(),
      item("Ocultar MyTube", #selector(NSApplication.hide(_:)), "h"),
      item("Ocultar Outros", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
      .separator(),
      item("Encerrar MyTube", #selector(NSApplication.terminate(_:)), "q"),
    ])
    menu("Arquivo", [
      item("Nova Aba", #selector(Janela.novaAbaVazia), "t"),
      item("Fechar Aba", #selector(Janela.fecharAbaAtual), "w"),
      .separator(),
      item("Aba Anterior", #selector(Janela.abaAnterior), "\t", [.control, .shift]),
      item("Próxima Aba", #selector(Janela.proximaAba), "\t", [.control]),
    ])
    menu("Editar", [
      item("Desfazer", Selector(("undo:")), "z"),
      item("Refazer", Selector(("redo:")), "z", [.command, .shift]),
      .separator(),
      item("Recortar", #selector(NSText.cut(_:)), "x"),
      item("Copiar", #selector(NSText.copy(_:)), "c"),
      item("Colar", #selector(NSText.paste(_:)), "v"),
      item("Selecionar Tudo", #selector(NSText.selectAll(_:)), "a"),
      .separator(),
      item("Buscar no YouTube", #selector(Janela.focarBusca), "f"),
      item("Buscar no YouTube ", #selector(Janela.focarBusca), "l"),
    ])
    var ver: [NSMenuItem] = SECOES.enumerated().map { i, s in
      item(s.nome, #selector(Janela.irParaSecao(_:)), "\(i + 1)", tag: i)
    }
    let abas = NSMenuItem(title: tr("Abas na Barra"), action: nil, keyEquivalent: "")
    abas.submenu = janela.menuDeAbas()
    ver += [abas]
    ver += [.separator(), item("Modo Cinema", #selector(Janela.alternarCinema), "c", [.command, .shift]),
            item("Aumentar", #selector(Janela.aumentarZoom), "+"),
            { let i = item("Aumentar ", #selector(Janela.aumentarZoom), "="); i.isHidden = true; i.allowsKeyEquivalentWhenHidden = true; return i }(),
            item("Diminuir", #selector(Janela.diminuirZoom), "-"),
            item("Tamanho Real", #selector(Janela.zoomNormal), "0"),
            .separator(),
            item("Recarregar", #selector(Janela.recarregar), "r"),
            .separator(),
            item("Tela Cheia", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])]
    menu("Visualizar", ver)
    menu("Navegar", [
      item("Início", #selector(Janela.irParaHome), "h", [.command, .shift]),
      .separator(),
      item("Voltar", #selector(Janela.voltar), "["),
      item("Avançar", #selector(Janela.avancar), "]"),
    ])
    let janelaMenu = NSMenu(title: tr("Janela"))
    janelaMenu.addItem(item("Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m"))
    janelaMenu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
    let raizJanela = NSMenuItem(); raizJanela.submenu = janelaMenu; barra.addItem(raizJanela)
    NSApp.windowsMenu = janelaMenu
    NSApp.mainMenu = barra
  }
}

let app = NSApplication.shared
let delegado = Delegado()
app.delegate = delegado
app.setActivationPolicy(.regular)
app.run()
