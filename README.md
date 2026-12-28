# MyTube

**Um feed realmente seu. Focado nos conteúdos que você se inscreveu pra assistir.**

Fork personalizado do [Brisa](https://github.com/pinhoco/Brisa) para macOS, com abas para múltiplos vídeos, reprodução em segundo plano, economia de memória estilo TabFreeze, playlists personalizadas da sua conta na barra e tipografia/botões fiéis ao YouTube original.

![O MyTube aberto nas Inscrições: grade com os vídeos mais novos dos canais assinados](docs/inscricoes.png)

O MyTube é um app nativo do macOS que abre o YouTube numa janela limpa: a página inicial é o feed das suas inscrições, os Shorts não aparecem e o vídeo ganha espaço. No macOS 26, a barra de cima usa o Liquid Glass do sistema.

> O MyTube é baseado no projeto aberto [pinhoco/Brisa](https://github.com/pinhoco/Brisa) (licença MIT) e não é afiliado ao YouTube nem ao Google. YouTube é marca do Google LLC. O app mostra o site do YouTube, com a sua conta, dentro de uma janela própria.

## O que ele faz

- **Seu feed primeiro.** O app já abre nos vídeos dos canais que você assina, em ordem de data, do mais novo pro mais antigo, sem a seção "Mais relevantes" no meio.
- **Sem Shorts.** Eles somem das listas, das buscas e dos canais. Link de Short abre como vídeo normal.
- **Barra de guias sempre visível para múltiplos vídeos:** clicar em um vídeo no feed abre automaticamente em uma nova aba em foco (com botão compacto de **Início**). **`⌘+clique`**, **clique do meio** e *Botão direito → Abrir em Nova Aba* abrem em segundo plano.
- **Reprodução em segundo plano:** vídeos continuam tocando normalmente ao trocar de aba ou seção.
- **Economia de RAM (estilo TabFreeze):**
  - Guias abertas em segundo plano nascem *lazy*/congeladas (0 MB de WebView) e iniciam o vídeo automaticamente ao entrar nelas.
  - Cache LRU enxuto de seções (mantém apenas a seção ativa + a última seção usada + *Música* se estiver tocando).
  - Páginas inativas do feed usam `isHidden` para interromper renderização de GPU.
  - Auto-congelamento configurável por inatividade (5, 15 ou 30 minutos; nunca congela abas tocando áudio/vídeo) e opção manual no botão direito da guia (*Congelar esta aba* / *Congelar outras abas*).
- **Restauração automática de sessão:** ao fechar ou atualizar o app, ele salva a seção atual e todas as guias abertas — e reabre tudo com as guias de vídeo congeladas para não pesar a memória na inicialização.
- **Abas na barra de cima + playlists da sua conta:** Inscrições, Assistir mais tarde, Indicações (a página inicial do YouTube), Histórico, Playlists, Canais e Música. Você pode esconder abas, **adicionar playlists direto da sua conta logada** e **reordenar os itens arrastando** no organizador da barra.
- **Botão minimalista de Início** (`⌘⇧H`) na toolbar para voltar rapidamente à home.
- **YouTube Music numa aba.** A aba Música abre o YouTube Music com a mesma conta, já logado. A música continua tocando enquanto você navega pelas outras abas, e a busca da barra procura no Music quando ele está aberto.
- **Página do vídeo limpa e fiel ao YouTube:** tipografia de títulos e botões nativos do YouTube original, player de borda a borda no modo teatro (e sem espaço vazio ao sair dele), descrição e comentários embaixo e recomendações opcionais ao lado.
- **Modo cinema** (⌘⇧C): só o vídeo na janela, com controles em vidro que somem sozinhos.
- **Grade que se adapta à janela:** de 1 a 6 colunas, conforme a largura.
- **Tema claro e escuro**, e **zoom da interface** com ⌘+ e ⌘−.
- **Português, inglês e espanhol.** O app segue o idioma do Mac. Nos ajustes dá pra escolher outro, e aí os botões do YouTube e do YouTube Music mudam junto.
- **Sua conta fica no seu Mac.** O login é feito com a sua conta do Google, dentro do app, e fica salvo só no seu computador. O MyTube não coleta nem envia dado nenhum.

## Instalar

Precisa de macOS 13 (Ventura) ou mais novo. Funciona em Mac com chip Apple e com Intel.

### Baixar o app pronto

1. Baixe o `MyTube-<versão>.zip` na página de [versões](../../releases).
2. Abra o zip e arraste o **MyTube** pra pasta **Aplicativos**.
3. Na primeira vez, o macOS avisa que o app é de um desenvolvedor não identificado (o app não tem a assinatura paga da Apple). Pra liberar: tente abrir o app uma vez, depois vá em **Ajustes do Sistema > Privacidade e Segurança** e clique em **Abrir Mesmo Assim**.

Se preferir pelo Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/MyTube.app
```

### Montar a partir do código

Precisa das ferramentas de linha de comando do Xcode (`xcode-select --install`).

```bash
git clone https://github.com/amendoyn/MyTube.git
cd MyTube
./montar.sh
```

O app é montado, instalado em `/Applications` e aberto. App montado no próprio Mac não passa pelo aviso do macOS.

## Atalhos

| Atalho | O que faz |
|---|---|
| ⌘1 a ⌘7 | Abre as abas, na ordem da barra |
| ⌘⇧H | Início (Inscrições) |
| ⌘T / ⌘W | Nova aba / Fechar aba |
| ⌃Tab / ⌃⇧Tab | Próxima aba / Aba anterior |
| ⌘F ou ⌘L | Busca |
| ⌘[ e ⌘] | Voltar e avançar |
| ⌘R | Recarregar |
| ⌘⇧C | Modo cinema |
| ⌘+ ⌘− ⌘0 | Aumentar, diminuir e voltar o tamanho da interface |
| ⌃⌘F | Tela cheia |

No modo cinema: espaço pausa, ← e → pulam 10 segundos, Esc sai e clique duplo põe em tela cheia.

## Ajustes

No botão da sua foto, no canto direito da barra, ficam os **Ajustes do app**: abas na barra (com **Adicionar playlist à barra…** e **Organizar barra…**), tema, idioma, recomendações ao lado dos comentários, tamanho da interface, pré-carregamento das abas e **Congelar abas inativas**.

## Como é feito (pra quem quer mexer)

- `fonte/main.swift`: a janela, a barra de cima, a barra de guias, congelamento/sessão, playlists personalizadas e organizador da barra.
- `fonte/Textos.swift`: os textos do app em português, inglês e espanhol. Pra traduzir pra outro idioma, é só acrescentar uma coluna.
- `web/estilo.css`: o visual que vai por cima do YouTube (mantendo tipografia e botões originais do YouTube).
- `web/tela.js`: as regras dentro da página (sem Shorts, abertura em abas, leitura de playlists da conta, modo teatro, modo cinema, troca de tema).
- `montar.sh`: compila pra Intel e Apple Silicon e instala. Com `--pacote`, gera o `.zip` em `dist/`.

O YouTube muda o site de tempos em tempos. Quando algo quebrar, quase sempre o conserto é no `estilo.css` ou no `tela.js`.

Pra testar sem mexer na tela, abra o app com `open --env YT_DEPURAR=<pasta> /Applications/MyTube.app`. Nessa pasta, um `comando.js` roda na página e a resposta vai pra `resultado.txt`, um arquivo vazio `foto` vira `foto.png` da página, e `ir.txt` abre o endereço escrito nele.

## Licença

[MIT](LICENSE). Use, copie e modifique à vontade.

---

### In English

MyTube is a customized macOS fork of [pinhoco/Brisa](https://github.com/pinhoco/Brisa) (MIT license) — a calm, minimal, native macOS YouTube app with a YouTube Music tab, multi-video tabs with always-visible tab bar, background video playback, TabFreeze-inspired lazy loading and inactivity auto-freeze (plus single last-section LRU cache), automatic session restore on relaunch, custom account playlists in the toolbar with drag-and-drop reordering, a minimalist Home button (`⌘⇧H`), and original YouTube titles and buttons. Your Google login stays on your Mac; the app collects nothing. Requires macOS 13 or later (Apple Silicon and Intel). Build it locally with `./montar.sh`. Not affiliated with YouTube or Google.
