import { findCityInText, loadCities } from './city-matcher.mjs';

const prTitle = process.argv[2] ?? process.env.PR_TITLE ?? '';
const cities = loadCities();
const matched = findCityInText(prTitle, cities);

if (!matched) {
  console.error('❌ Título do Pull Request inválido!');
  console.error(`Título recebido: "${prTitle}"`);
  console.error(
    'É obrigatório incluir o nome de uma cidade válida de public/data/cities.json no título do PR.'
  );
  console.error('Exemplos: "feat(Recife): adiciona novo sprite" ou "[São Paulo] fix: ajuste no mapa"');
  process.exit(1);
}

console.log(`✅ Cidade validada no título do PR: ${matched.name} (${matched.id})`);
