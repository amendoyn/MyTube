// Textos do app em cada idioma. A chave é o texto em português; as traduções ficam ao lado.
// Pra acrescentar um idioma: um caso novo em Idioma, uma coluna nova em cada linha de TRADUCOES
// e um bloco novo em textosDaPagina().
//
// Qual idioma usar: o que a pessoa escolheu nos Ajustes do app (Idioma) ou, no Automático, o do Mac
// (Ajustes do Sistema > Geral > Idioma e Região). Mac em português mostra português, em espanhol mostra
// espanhol e, em qualquer outro idioma, inglês. O site do YouTube dentro do app segue o idioma da conta dele.
import Foundation

enum Idioma: String, CaseIterable {
  case pt, en, es
  var nome: String {
    switch self {
    case .pt: return "Português"
    case .en: return "English"
    case .es: return "Español"
    }
  }
}

// "auto", "pt", "en" ou "es", salvo nos ajustes
var escolhaDeIdioma: String { UserDefaults.standard.string(forKey: "idioma") ?? "auto" }

var idiomaAtual: Idioma {
  if let i = Idioma(rawValue: escolhaDeIdioma) { return i }
  let doMac = Locale.preferredLanguages.first?.lowercased() ?? "en"
  if doMac.hasPrefix("pt") { return .pt }
  if doMac.hasPrefix("es") { return .es }
  return .en
}

// tr("Inscrições") devolve o texto no idioma atual; sem tradução, devolve o próprio português
func tr(_ pt: String) -> String {
  switch idiomaAtual {
  case .pt: return pt
  case .en: return TRADUCOES[pt]?.en ?? pt
  case .es: return TRADUCOES[pt]?.es ?? pt
  }
}

let TRADUCOES: [String: (en: String, es: String)] = [
  // abas
  "Inscrições": ("Subscriptions", "Suscripciones"),
  "Assistir mais tarde": ("Watch later", "Ver más tarde"),
  "Indicações": ("Recommended", "Recomendados"),
  "Histórico": ("History", "Historial"),
  "Playlists": ("Playlists", "Listas"),
  "Canais": ("Channels", "Canales"),
  "Música": ("Music", "Música"),
  "Inscrições fica sempre na barra": ("Subscriptions always stays in the bar", "Suscripciones siempre queda en la barra"),
  "Início": ("Home", "Inicio"),
  "Ir para a página inicial (⌘⇧H)": ("Go to home page (⌘⇧H)", "Ir a la página de inicio (⌘⇧H)"),
  "Adicionar playlist à barra…": ("Add playlist to bar…", "Añadir lista a la barra…"),
  "Organizar barra…": ("Organize bar…", "Organizar barra…"),
  "Organizar barra de abas": ("Organize tab bar", "Organizar barra de pestañas"),
  "Nome na barra": ("Name in bar", "Nombre en la barra"),
  "Link ou ID da playlist do YouTube": ("YouTube playlist URL or ID", "Enlace o ID de la lista de YouTube"),
  "Adicionar": ("Add", "Añadir"),
  "Cancelar": ("Cancel", "Cancelar"),
  "Remover": ("Remove", "Eliminar"),
  "Subir": ("Move Up", "Subir"),
  "Descer": ("Move Down", "Bajar"),
  "Restaurar padrão": ("Reset to default", "Restaurar predeterminado"),
  "Link ou ID de playlist inválido.": ("Invalid playlist link or ID.", "Enlace o ID de lista no válido."),
  "Playlist personalizada": ("Custom playlist", "Lista personalizada"),
  "Arraste os itens ou use ↑ ↓ para reordenar": ("Drag items or use ↑ ↓ to reorder", "Arrastra los elementos o usa ↑ ↓ para reordenar"),
  "Ex.: Estudos": ("e.g. Study", "Ej.: Estudios"),
  "Ex.: https://www.youtube.com/playlist?list=PL...": ("e.g. https://www.youtube.com/playlist?list=PL...", "Ej.: https://www.youtube.com/playlist?list=PL..."),
  "Essa playlist já está na barra.": ("This playlist is already in the bar.", "Esta lista ya está en la barra."),
  "Escolher playlists da sua conta": ("Choose playlists from your account", "Elegir listas de tu cuenta"),
  "Carregando suas playlists…": ("Loading your playlists…", "Cargando tus listas…"),
  "Nenhuma playlist encontrada. Verifique se você está logado na sua conta.": ("No playlists found. Make sure you are signed in to your account.", "No se encontraron listas. Asegúrate de haber iniciado sesión."),
  "Colar link manualmente…": ("Paste link manually…", "Pegar enlace manualmente…"),
  "Salvar na barra": ("Save to bar", "Guardar en la barra"),
  "Atualizar lista": ("Refresh list", "Actualizar lista"),

  // barra de cima
  "Voltar": ("Back", "Atrás"),
  "Avançar": ("Forward", "Adelante"),
  "Navegar": ("Navigate", "Navegar"),
  "Seções": ("Sections", "Secciones"),
  "Buscar no YouTube": ("Search YouTube", "Buscar en YouTube"),
  "Modo cinema": ("Cinema mode", "Modo cine"),
  "Modo cinema: só o vídeo na janela (⌘⇧C)": ("Cinema mode: just the video in the window (⌘⇧C)", "Modo cine: solo el video en la ventana (⌘⇧C)"),
  "Tema": ("Theme", "Tema"),
  "Alternar modo claro e escuro": ("Switch between light and dark mode", "Cambiar entre modo claro y oscuro"),
  "Conta": ("Account", "Cuenta"),

  // menu da conta
  "Conta do YouTube": ("YouTube account", "Cuenta de YouTube"),
  "Entrar na conta do Google": ("Sign in with Google", "Iniciar sesión con Google"),
  "Trocar de conta": ("Switch account", "Cambiar de cuenta"),
  "Notificações": ("Notifications", "Notificaciones"),
  "Configurações do YouTube": ("YouTube settings", "Configuración de YouTube"),
  "Sair da conta": ("Sign out", "Cerrar sesión"),

  // ajustes do app
  "Ajustes do app": ("App settings", "Ajustes de la app"),
  "Abas na barra": ("Tabs in the bar", "Pestañas en la barra"),
  "Escuro": ("Dark", "Oscuro"),
  "Claro": ("Light", "Claro"),
  "Recomendações ao lado dos comentários": ("Recommendations next to comments", "Recomendaciones junto a los comentarios"),
  "Tamanho: %d%%": ("Size: %d%%", "Tamaño: %d%%"),
  "Aumentar": ("Zoom In", "Ampliar"),
  "Diminuir": ("Zoom Out", "Reducir"),
  "Tamanho normal": ("Actual Size", "Tamaño real"),
  "Tamanho da interface": ("Interface size", "Tamaño de la interfaz"),
  "Desligado (carrega ao clicar)": ("Off (loads when clicked)", "Desactivado (carga al hacer clic)"),
  "Principais": ("Main tabs", "Principales"),
  "e": ("and", "y"),
  "Todas as abas": ("All tabs", "Todas las pestañas"),
  "Cada aba carregada usa uns 400 a 650 MB de memória": ("Each loaded tab uses about 400 to 650 MB of memory", "Cada pestaña cargada usa unos 400 a 650 MB de memoria"),
  "Pré-carregar abas": ("Preload tabs", "Precargar pestañas"),
  "Idioma": ("Language", "Idioma"),
  "Automático (do Mac)": ("Automatic (Mac language)", "Automático (idioma del Mac)"),

  // menus de cima
  "Sobre o MyTube": ("About MyTube", "Acerca de MyTube"),
  "Ocultar MyTube": ("Hide MyTube", "Ocultar MyTube"),
  "Ocultar Outros": ("Hide Others", "Ocultar otros"),
  "Encerrar MyTube": ("Quit MyTube", "Salir de MyTube"),
  "Arquivo": ("File", "Archivo"),
  "Nova Aba": ("New Tab", "Nueva pestaña"),
  "Fechar Aba": ("Close Tab", "Cerrar pestaña"),
  "Próxima Aba": ("Show Next Tab", "Mostrar pestaña siguiente"),
  "Aba Anterior": ("Show Previous Tab", "Mostrar pestaña anterior"),
  "Abrir em Nova Aba": ("Open in New Tab", "Abrir en una pestaña nueva"),
  "Carregando…": ("Loading…", "Cargando…"),
  "Fechar aba": ("Close tab", "Cerrar pestaña"),
  "Nova aba de vídeo (⌘T)": ("New video tab (⌘T)", "Nueva pestaña de video (⌘T)"),
  "Congelar esta aba": ("Freeze this tab", "Congelar esta pestaña"),
  "Congelar outras abas": ("Freeze other tabs", "Congelar otras pestañas"),
  "Congelar abas inativas": ("Auto-freeze inactive tabs", "Congelar pestañas inactivas"),
  "Desligado": ("Off", "Desactivado"),
  "5 minutos": ("5 minutes", "5 minutos"),
  "15 minutos": ("15 minutes", "15 minutos"),
  "30 minutos": ("30 minutes", "30 minutos"),
  "Aba congelada (clique para carregar)": ("Frozen tab (click to load)", "Pestaña congelada (clic para cargar)"),
  "Vídeo": ("Video", "Video"),
  "Editar": ("Edit", "Edición"),
  "Desfazer": ("Undo", "Deshacer"),
  "Refazer": ("Redo", "Rehacer"),
  "Recortar": ("Cut", "Cortar"),
  "Copiar": ("Copy", "Copiar"),
  "Colar": ("Paste", "Pegar"),
  "Selecionar Tudo": ("Select All", "Seleccionar todo"),
  "Visualizar": ("View", "Visualización"),
  "Abas na Barra": ("Tabs in Bar", "Pestañas en la barra"),
  "Modo Cinema": ("Cinema Mode", "Modo cine"),
  "Tamanho Real": ("Actual Size", "Tamaño real"),
  "Recarregar": ("Reload", "Volver a cargar"),
  "Tela Cheia": ("Enter Full Screen", "Pantalla completa"),
  "Janela": ("Window", "Ventana"),
  "Minimizar": ("Minimize", "Minimizar"),
  "Zoom": ("Zoom", "Zoom"),
]

// textos que aparecem dentro da página (modo cinema e "A seguir"), entregues ao tela.js
func textosDaPagina() -> [String: String] {
  switch idiomaAtual {
  case .pt: return [
    "aSeguir": "A seguir",
    "sair": "Sair do modo cinema (Esc)",
    "voltar": "Voltar 10 segundos (←)",
    "tocar": "Tocar ou pausar (espaço)",
    "avancar": "Avançar 10 segundos (→)",
  ]
  case .en: return [
    "aSeguir": "Up next",
    "sair": "Exit cinema mode (Esc)",
    "voltar": "Back 10 seconds (←)",
    "tocar": "Play or pause (space)",
    "avancar": "Forward 10 seconds (→)",
  ]
  case .es: return [
    "aSeguir": "A continuación",
    "sair": "Salir del modo cine (Esc)",
    "voltar": "Atrás 10 segundos (←)",
    "tocar": "Reproducir o pausar (espacio)",
    "avancar": "Adelante 10 segundos (→)",
  ]
  }
}
