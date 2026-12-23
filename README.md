# Bakehouse — pipeline medalhão + dashboard AI/BI no Databricks

Pipeline de dados em arquitetura medalhão (bronze → silver → gold) sobre o
`samples.bakehouse` (48 franquias em 9 países), com um dashboard AI/BI por cima e
deploy automatizado por GitHub Actions. Tudo é um Declarative Automation Bundle.

## Arquitetura

```
samples.bakehouse (somente leitura)
        │
        ▼
<catálogo>.bronze   ingestão 1:1 + metadados (_ingested_at, _source_table)
        │
        ▼
<catálogo>.silver   tipos corretos, datas derivadas, país padronizado (US/USA → United States),
        │           transações enriquecidas, expectations, ai_analyze_sentiment nos reviews
        ▼
<catálogo>.gold     marts de BI: vendas diárias, produto, franquia (com lat/long), país,
        │           top clientes, sentimento por franquia
        ▼
Dashboard AI/BI     KPIs, série diária, produtos, ranking, mapa, meio de pagamento, sentimento
```

- **Um único pipeline serverless** (Lakeflow Declarative Pipelines) para as três camadas.
- **Um schema por camada**, com nomes exatos `bronze`, `silver` e `gold`, declarados como
  recursos `schemas:` do bundle. A tabela não repete a camada: é `silver.customers`, nunca
  `silver_customers`.
- **Um job** orquestra o pipeline (diário em prod, pausado em dev).

## A regra de ouro: o catálogo nunca é escrito no código

O único valor que muda entre dev e prod é o catálogo, e quem decide é o bundle:

| Onde | Como o catálogo aparece |
|---|---|
| `databricks.yml` | só em `targets.<alvo>.variables.catalog` |
| YAMLs de `resources/` | `${var.catalog}` |
| SQL do pipeline | `${medallion_catalog}` (vem do `configuration:` do pipeline) |
| Dashboard | não aparece: o recurso injeta `dataset_catalog` / `dataset_schema` |

Os schemas seguem o mesmo princípio: o pipeline recebe `${resources.schemas.<camada>.name}`,
então o recurso do bundle é a fonte única do nome. Nada de `USE CATALOG`.

Um catálogo escrito no código faz o deploy de prod ficar verde, o pipeline rodar verde e as
tabelas irem parar no catálogo errado, sem nenhum erro. Os testes offline barram isso.

| Target | Catálogo | Quem faz deploy |
|---|---|---|
| `dev` (padrão) | `bakehouse_dev` | você, da sua máquina |
| `prod` | `bakehouse` | só o GitHub Actions, com o service principal e aprovação humana |

## Estrutura

```
databricks.yml                         variáveis e targets (único lugar com nome de catálogo)
resources/
  schemas.yml                          bronze / silver / gold
  bakehouse.pipeline.yml               pipeline serverless + configuration
  bakehouse.job.yml                    job que roda o pipeline
  bakehouse.dashboard.yml              dashboard AI/BI
src/pipelines/bakehouse/transformations/
  bronze/  silver/  gold/              um arquivo .sql por tabela, na pasta da sua camada
src/dashboards/bakehouse.lvdash.json   dashboard (sem catálogo nem schema)
tests/test_bundle_conventions.py       testes offline das convenções
.github/workflows/databricks.yaml      CI/CD
```

## Setup (uma vez)

1. **Catálogos.** O bundle cria os schemas, mas não os catálogos. Crie `bakehouse_dev` e
   `bakehouse` (ou ajuste `variables.catalog` em cada target).
2. **SQL Warehouse.** O dashboard procura o warehouse pelo nome
   (`variables.warehouse_id.lookup`). Troque o nome se o seu for outro.
3. **Service principal do CI** (o application ID dele está em `targets.prod`):
   - `USE CATALOG` e `CREATE SCHEMA` no catálogo de prod;
   - `CAN_USE` no warehouse (o grupo `users` já costuma ter);
   - `CAN_MANAGE` na pasta `/Workspace/databricks_claude_code_ao_vivo` (o `root_path` de prod).
     Criar pasta na raiz de `/Workspace` exige admin.
4. **Secret OAuth do service principal com escopo `all-apis`.** Um secret com escopo
   restrito (ex.: `access-management:read`) não consegue token para as APIs do workspace e o
   CI falha com `invalid_client`. Para gerar e gravar no GitHub sem o valor passar pela tela:
   ```bash
   databricks service-principal-secrets-proxy create <id-numérico-do-sp> --lifetime 63072000s -o json \
     | python3 -c "import sys,json;print(json.load(sys.stdin)['secret'],end='')" \
     | gh secret set DATABRICKS_CLIENT_SECRET -R <owner>/<repo>
   gh secret set DATABRICKS_CLIENT_ID -R <owner>/<repo> --body <application-id-do-sp>
   ```
5. **Environment `prod` no GitHub com reviewer.** Se ele não existir, o GitHub cria sozinho
   na primeira execução, **sem aprovação**.
   ```bash
   gh api --method PUT repos/<owner>/<repo>/environments/prod \
     --input - <<< '{"reviewers":[{"type":"User","id":<seu-id-numérico-do-github>}]}'
   ```

## Rodando em dev

```bash
uv sync --dev                                   # dependências
databricks bundle validate --target dev
databricks bundle deploy --target dev
databricks bundle run --target dev bakehouse_medallion_job
```

O target `dev` fixa o perfil `dbc-a1190846-2343` porque o `~/.databrickscfg` tem dois perfis
para o mesmo host. Ajuste `workspace.profile` para o seu.

### Deu certo? Confira os números

| Entidade | Fonte | Bronze | Silver |
|---|---|---|---|
| transactions | 3.333 | 3.333 | 3.333 |
| franchises | 48 | 48 | 48 |
| customers | 300 | 300 | 300 |
| suppliers | 27 | 27 | — |
| reviews | 204 | 204 | 204 |

Todo mart de vendas da gold soma **receita 66.471** e **3.333 pedidos** (ticket médio ≈ 19,94).

## Testes

```bash
DATABRICKS_SKIP_CONNECT=1 uv run pytest     # offline, como no CI
uv run ruff check .
```

Os testes não precisam de workspace. Eles garantem que:
- nenhum catálogo dos targets aparece no SQL, nos YAMLs de recurso ou no dashboard
  (os nomes são lidos dos próprios targets, então um target novo já fica coberto);
- todo `CREATE` escreve em `${medallion_catalog}.${<camada>_schema}.<arquivo>`, na pasta certa;
- todo `${...}` usado no SQL está declarado no `configuration:` do pipeline (um
  `${bronze_shema}` com erro de digitação deploya verde e só quebra ao rodar);
- os schemas têm os nomes exatos e o pipeline e o dashboard estão ligados ao bundle.

Sem `DATABRICKS_SKIP_CONNECT=1`, o `conftest.py` abre uma sessão Databricks Connect para
testes que usem a fixture `spark`.

## CI/CD (GitHub Actions)

| Evento | Jobs |
|---|---|
| PR para `master` | `lint + pytest` → `bundle validate (prod)` |
| push em `master` | os dois acima → `bundle deploy (prod)`, que **espera aprovação** no environment `prod` |

- A autenticação é OAuth M2M do service principal (`DATABRICKS_AUTH_TYPE: oauth-m2m`).
- Em prod, o job e o pipeline rodam como o service principal (`run_as`), quem quer que faça o deploy.
- O deploy de prod é serializado (`concurrency`) porque todos escrevem o mesmo state.

## Armadilhas que já aconteceram aqui

- **`mode: development` renomeia os schemas** para `dev_<usuário>_bronze`, e `name_prefix: ""`
  não desliga isso. Por isso o target dev não usa esse modo e declara os presets à mão.
- **O workflow tem de estar em `.github/workflows/`** (sem ponto antes de `workflows`), e os
  gatilhos têm de usar o nome real do branch padrão (`master` aqui), senão nada dispara.
- **Sem `DATABRICKS_AUTH_TYPE`,** um secret errado aparece só como o genérico
  `cannot configure default credentials`.
- **Em prod, o dono dos schemas é o service principal.** Ser dono do catálogo não dá leitura
  nos objetos de outro dono, e o dashboard consulta com a credencial de quem o abre. Por isso
  o target prod declara `grants` de `USE_SCHEMA` + `SELECT`. Para compartilhar com mais
  pessoas, troque o principal por um grupo.
- **Nomes de franquia se repetem** ("Sugar Rush" em Melbourne e em Berlim). Agrupe por
  `franchise_label` (nome + cidade), não por `franchise_name`.
- **`ai_analyze_sentiment` não é determinístico:** contagens de sentimento podem variar um
  pouco entre refreshes completos.
- **Para trocar o catálogo de um ambiente que já existe,** o pipeline precisa ser recriado:
  `bundle destroy` no target e, se os schemas já existirem no catálogo novo,
  `bundle deployment bind <camada> <catálogo>.<camada>` antes do `deploy`.
- **O `bundle.name` continua `databricks_claude_code_ao_vivo`,** o nome antigo do repositório.
  O Databricks usa esse nome para saber quais recursos pertencem ao bundle, e o `root_path`
  de prod deriva dele. Trocá-lo faria o próximo deploy criar pipeline, job e dashboard
  duplicados em vez de atualizar os existentes.

## Créditos

Projeto desenvolvido a partir da aula ao vivo
[Databricks + IA: O Workflow Completo de Desenvolvimento com Claude Code](https://www.youtube.com/watch?v=0l-DZkniRSg)
(Jornada de Dados), com o repositório de referência
[MateusKasuya/databricks_claude_code](https://github.com/MateusKasuya/databricks_claude_code).
A partir dessa base, implementei o pipeline medalhão sobre `samples.bakehouse`, o dashboard
AI/BI, os ambientes dev/prod com service principal e a CI/CD com aprovação manual.
