# Céu Livre 3D ✈️

Jogo de avião **3D de mundo aberto** para Android, feito com a [Godot Engine](https://godotengine.org) 4.8.
Explore um arquipélago tropical em voo livre: sobrevoe a cidade costeira, pouse no aeroporto,
contorne o farol e descubra cada ilha no minimapa.

Arte de conceito do cenário (Canva): https://canva.link/2ereehpdmf967pw

## O mundo

- Mundo de 6,4 × 6,4 km com 6 ilhas geradas por código: montanhas, praias, florestas e neve nos picos
- Mar animado com brilho do sol, nuvens à deriva e céu com névoa de distância
- Cidade costeira com prédios, ruas, píer e barcos balançando
- Aeroporto com pista iluminada, terminal, hangares, torre de controle e biruta
- Farol, turbinas eólicas girando e ponte ligando duas ilhas
- Minimapa de exploração com lugares para descobrir
- Carros na cidade, outros aviões, barcos e balões de ar quente
- Desafio opcional dos anéis dourados (botão DESAFIO)

## Como jogar

| Controle | Toque | Teclado |
| --- | --- | --- |
| Subir / descer / inclinar | Joystick esquerdo | `W A S D` ou setas |
| Acelerador | Deslizar o controle **MOTOR** | `Shift` / `Ctrl` |
| Freio | Abaixar o acelerador | `Espaço` |
| Trocar câmera | Botão **CÂMERA** | `C` |
| Reiniciar voo | Botão **REINICIAR** | `R` |

Câmeras: perseguição, cabine e cinematográfica. Cuidado com o estol: se voar devagar demais
com o nariz para cima, o avião perde sustentação.

## Atualização obrigatória (GitHub)

Toda atualização é publicada aqui no GitHub e o app se atualiza a partir daqui:

1. Ao abrir (e a cada 10 minutos), o app consulta a **última Release** deste repositório.
2. Se houver uma versão mais nova que a instalada, aparece a tela de
   **ATUALIZAÇÃO OBRIGATÓRIA** e o jogo fica bloqueado.
3. O botão **ATUALIZAR AGORA** baixa o APK da Release e abre o instalador do Android
   (o Android sempre pede a confirmação final e, na primeira vez, a permissão para
   instalar apps desta fonte).
4. Mesmo sem internet, se o app já souber de uma versão nova, o bloqueio continua.

> O repositório precisa ser **público** para o app conseguir ler as Releases e baixar
> o APK sem senha.

## Como lançar uma nova versão

1. Faça as mudanças no jogo.
2. Aumente `APP_VERSION` em `scripts/main.gd` (ex.: `0.2.0`).
3. Descreva as novidades no `CHANGELOG.md` em uma seção `## [0.2.0]`.
4. Envie para a branch `main`.

O GitHub Actions (`.github/workflows/release.yml`) compila o APK assinado, cria a
Release `v0.2.0` com o APK anexado e, a partir daí, todos os apps instalados passam
a exigir a atualização.

### Assinatura (importante)

O Android só atualiza um app se o APK novo tiver **a mesma assinatura** do instalado.
Por isso o workflow usa uma chave fixa guardada nos *secrets* do repositório
(Settings → Secrets and variables → Actions):

- `ANDROID_KEYSTORE_BASE64` — arquivo `.keystore` em base64
- `ANDROID_KEYSTORE_USER` — alias da chave
- `ANDROID_KEYSTORE_PASSWORD` — senha da chave

Guarde uma cópia da keystore em local seguro: sem ela, não é possível atualizar o app
já instalado nos celulares.

## Rodando no computador

Abra o projeto na Godot 4.8 e aperte ▶, ou:

```bash
godot --path .
# gerar prints de divulgação:
godot --path . --rendering-driver opengl3 -- --screenshot=docs/screenshots/print-1.png --shot=1
```

## Estrutura

- `scripts/main.gd` — o jogo inteiro (mundo procedural, voo, HUD, atualização)
- Som do motor gerado por código em tempo de execução
- Arte de conceito do cenário feita no Canva (link no topo)
- `.github/workflows/release.yml` — compila e publica o APK a cada versão nova
