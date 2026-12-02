-- 038_seed_class9_sub_concepts.sql
-- Class 9 topic lists (sub-concepts) for every chapter that has none.
-- Source: drafted from general knowledge of the SCERT Telangana Class 9 syllabus,
-- NOT read from the printed textbooks. Every row is 'unverified' until a teacher checks it.
-- English topics follow the unit structure (three readings + skills sections).
-- Telugu and Hindi topics are a lesson-structure template only, not lesson-specific content.
-- Additive and repeatable: chapters that already have sub-concepts are skipped.
-- Undo: delete from ae_curriculum.sub_concepts where verification_status = 'unverified'
--       and created_at >= '2026-12-01' and chapter_id in (select id from ae_curriculum.chapters where class = 9);

alter table ae_curriculum.sub_concepts
  add column if not exists verification_status text not null default 'unverified'
  check (verification_status in ('unverified', 'teacher_verified'));

-- 1. Content subjects: Mathematics, Physical Science, Biological Science, Social Studies
with src(subject, ch, topics) as (values
 ('Mathematics', 1, 'Rational numbers and their decimal forms|Finding rational numbers between two rationals|Irrational numbers|Locating irrational numbers on the number line|Real numbers and successive magnification|Operations on real numbers|Rationalising the denominator|Laws of exponents for real numbers|Surds'),
 ('Mathematics', 3, 'History of geometry|Euclid definitions of point, line and plane|Axioms and postulates|The five postulates of Euclid|Equivalent versions of the fifth postulate|Theorems, conjectures and proof'),
 ('Mathematics', 4, 'Basic terms: line, ray, segment, collinear points|Intersecting and non-intersecting lines|Pairs of angles: complementary, supplementary, adjacent, linear pair|Vertically opposite angles|Parallel lines and a transversal|Corresponding, alternate and co-interior angles|Lines parallel to the same line|Angle sum property of a triangle|Exterior angle of a triangle'),
 ('Mathematics', 5, 'Need for locating a position|Cartesian system: axes, origin and quadrants|Coordinates of a point: abscissa and ordinate|Points lying on the axes|Plotting a point on the plane|Signs of coordinates in each quadrant'),
 ('Mathematics', 6, 'Forming a linear equation in two variables|Standard form ax + by + c = 0|Solutions of a linear equation|Graph of a linear equation|Solving real-life problems using graphs|Equations of lines parallel to the axes|Equations of the x-axis and y-axis'),
 ('Mathematics', 7, 'Congruence of figures and triangles|SAS congruence rule|ASA and AAS congruence rules|Properties of an isosceles triangle|SSS congruence rule|RHS congruence rule|Relation between sides and angles of a triangle|Triangle inequality'),
 ('Mathematics', 8, 'Angle sum property of a quadrilateral|Types of quadrilaterals|Properties of a parallelogram|A diagonal divides a parallelogram into two congruent triangles|Conditions for a quadrilateral to be a parallelogram|Properties of diagonals|Rectangle, rhombus and square as special parallelograms|Midpoint theorem and its converse'),
 ('Mathematics', 9, 'Collection of data: primary and secondary|Ungrouped frequency distribution|Grouped frequency distribution and class intervals|Mean of ungrouped and grouped data|Mean by the deviation method|Median|Mode|Choosing a suitable measure of central tendency'),
 ('Mathematics', 10, 'Surface area and volume of cube and cuboid|Right prism|Curved and total surface area of a cylinder|Volume of a cylinder|Slant height and surface area of a cone|Volume of a cone|Surface area of a sphere and hemisphere|Volume of a sphere and hemisphere'),
 ('Mathematics', 11, 'Area of a planar region and its properties|Figures on the same base and between the same parallels|Parallelograms on the same base and between the same parallels|Triangles on the same base and between the same parallels|Triangle and parallelogram on the same base|Problems on areas'),
 ('Mathematics', 12, 'Terms: chord, arc, segment and sector|Angle subtended by a chord at the centre|Perpendicular from the centre to a chord|Circle through three points|Equal chords and their distance from the centre|Angle subtended by an arc at the centre and on the circle|Angles in the same segment|Cyclic quadrilaterals'),
 ('Mathematics', 13, 'Basic constructions: perpendicular bisector and angle bisector|Constructing standard angles|Triangle given base, a base angle and sum of the other two sides|Triangle given base, a base angle and difference of the other two sides|Triangle given perimeter and two base angles|Circle segment given a chord and an angle'),
 ('Mathematics', 14, 'Words of chance and likelihood|Random experiments and outcomes|Equally likely outcomes|Trials and events|Experimental probability|Probability from frequency data|Uses of probability in daily life'),
 ('Mathematics', 15, 'Mathematical statements|Verifying statements|Deductive reasoning|Theorems, conjectures and axioms|What is a mathematical proof|Counter-examples'),

 ('Physical Science', 1, 'States of matter|Properties of solids, liquids and gases|Diffusion|Matter is made of particles|Space and attraction between particles|Effect of temperature on change of state|Melting point, boiling point and latent heat|Effect of pressure on change of state|Evaporation and the factors affecting it'),
 ('Physical Science', 2, 'Motion is relative|Distance and displacement|Average speed and average velocity|Instantaneous speed and velocity|Uniform motion|Non-uniform motion|Acceleration|Equations of uniformly accelerated motion|Distance-time and velocity-time graphs'),
 ('Physical Science', 3, 'Early ideas about motion: Aristotle and Galileo|First law of motion and inertia|Mass and inertia|Net force|Linear momentum|Second law of motion|Atwood machine|Third law of motion|Conservation of momentum|Impulse'),
 ('Physical Science', 4, 'Refraction of light|Refractive index: absolute and relative|Laws of refraction and Snell law|Total internal reflection and critical angle|Applications: mirage, optical fibre, diamond|Refraction through a glass slab|Lateral shift and vertical shift'),
 ('Physical Science', 5, 'Uniform circular motion|Centripetal acceleration and centripetal force|Universal law of gravitation|Free fall and acceleration due to gravity|Weight and weightlessness|Centre of gravity|Stability of objects'),
 ('Physical Science', 6, 'Pure substances and mixtures|Homogeneous and heterogeneous mixtures|Solutions and their concentration|Suspensions and colloids|Tyndall effect|Separating mixtures: evaporation, centrifugation, separating funnel|Sublimation and chromatography|Distillation and fractional distillation|Elements and compounds'),
 ('Physical Science', 7, 'Law of conservation of mass|Law of constant proportions|Dalton atomic theory|Atoms and symbols of elements|Atomic mass|Molecules and atomicity|Ions and valency|Writing chemical formulae|Molecular mass and formula unit mass|Mole concept and molar mass|Chemical equations and balancing|Types of chemical reactions'),
 ('Physical Science', 8, 'Density and relative density|Measuring relative density|Why objects float or sink|Pressure in fluids|Atmospheric pressure and the barometer|Pressure at a depth in a liquid|Buoyancy and Archimedes principle|Pascal principle and hydraulic machines'),
 ('Physical Science', 9, 'Sub-atomic particles: electron, proton, neutron|Thomson model of the atom|Rutherford alpha scattering experiment and nuclear model|Bohr model of the atom|Distribution of electrons in shells|Valency|Atomic number and mass number|Isotopes and their uses'),
 ('Physical Science', 10, 'Scientific meaning of work|Work done by a constant force|Energy and its forms|Kinetic energy|Potential energy|Mechanical energy|Conservation of energy|Power'),
 ('Physical Science', 11, 'Temperature and thermal equilibrium|Heat as energy in transit|Specific heat|Method of mixtures|Evaporation|Condensation|Humidity, dew and fog|Boiling|Melting and latent heat of fusion|Freezing'),
 ('Physical Science', 12, 'Production of sound|Propagation of sound and need for a medium|Longitudinal and transverse waves|Wavelength, amplitude, frequency and speed of sound|Pitch, loudness and quality|Reflection of sound and echo|Reverberation|Range of hearing|Ultrasound and its applications|SONAR'),

 ('Biological Science', 1, 'Discovery of the cell and cell theory|Cell membrane|Cell wall|Nucleus|Cytoplasm and cell organelles|Endoplasmic reticulum, Golgi complex and lysosomes|Mitochondria and plastids|Vacuoles|Prokaryotic and eukaryotic cells'),
 ('Biological Science', 2, 'Tissues in plants|Meristematic tissue|Dermal tissue: epidermis and stomata|Ground tissue: parenchyma, collenchyma, sclerenchyma|Vascular tissue: xylem|Vascular tissue: phloem'),
 ('Biological Science', 3, 'Tissues in animals|Epithelial tissue|Connective tissue: bone, cartilage, ligament, tendon, adipose|Blood as a connective tissue|Muscular tissue: striated, smooth, cardiac|Nervous tissue'),
 ('Biological Science', 4, 'Movement of substances in and out of the cell|Diffusion|Osmosis|Semi-permeable membrane experiments|Hypotonic, isotonic and hypertonic solutions|Plasmolysis|Reverse osmosis|Importance of diffusion and osmosis in living things'),
 ('Biological Science', 5, 'Variation among living organisms|Need for classification|History of classification|Hierarchy of classification|Kingdom Monera and Protista|Kingdom Fungi|Kingdom Plantae and its divisions|Kingdom Animalia and its phyla|Vertebrate classes|Binomial nomenclature'),
 ('Biological Science', 6, 'Stimulus, sense organs and the brain|Structure of the eye and vision|Eye defects and care of the eyes|Structure of the ear, hearing and balance|Nose and sense of smell|Tongue and sense of taste|Skin and sense of touch'),
 ('Biological Science', 7, 'What is behaviour|Instinct|Imprinting|Conditioning|Imitation|Human behaviour|Animal intelligence and communication'),
 ('Biological Science', 8, 'Need to increase food production|High-yielding varieties|Irrigation and water management|Cropping patterns: mixed cropping and crop rotation|Plant nutrients, manures and fertilisers|Organic farming and biofertilisers|Crop protection: pests, pesticides and biological control|Storage of grain'),
 ('Biological Science', 9, 'Ecosystem and habitat|Adaptations of desert plants and animals|Adaptations in marine ecosystems and their zones|Adaptations in freshwater ecosystems|Adaptations to temperature: hibernation and aestivation|Mangroves and other special adaptations'),
 ('Biological Science', 10, 'Soil formation and properties|Soil fertility|Causes of soil pollution: agricultural, industrial and urban waste|Biodegradable and non-biodegradable waste|Biomagnification|Effects of soil pollution|Solid waste management and the 4R principle|Bioremediation and soil conservation'),
 ('Biological Science', 11, 'What are biogeochemical cycles|Water cycle|Nitrogen cycle|Carbon cycle|Oxygen cycle|Greenhouse effect and global warming|Ozone layer and its depletion'),

 ('Social Studies', 1, 'Origin of the universe and the Earth|Interior of the Earth: crust, mantle, core|Movement of continents and plates|Grid: latitudes and longitudes|Time zones and standard time'),
 ('Social Studies', 2, 'First-order landforms: continents and ocean basins|Plate tectonics|Second-order landforms: mountains, plateaus, plains|Volcanoes and earthquakes|Weathering and erosion|Landforms made by rivers, glaciers, wind and waves'),
 ('Social Studies', 3, 'Water cycle|Distribution of water on Earth|Relief of the ocean floor|Salinity of ocean water|Ocean temperature|Waves, tides and currents|Oceans as a resource'),
 ('Social Studies', 4, 'Composition of the atmosphere|Layers of the atmosphere|Insolation and distribution of temperature|Pressure belts|Winds: planetary, seasonal and local|Humidity, condensation and types of rainfall'),
 ('Social Studies', 5, 'Biosphere and ecosystems|Types of natural vegetation|Human impact: depletion of resources and pollution|Global warming|Conservation of the biosphere'),
 ('Social Studies', 6, 'Types of farming in India|Cropping seasons: kharif, rabi, zaid|Major crops and where they grow|Irrigation and other inputs|Green Revolution and its effects|Challenges for farmers and food security'),
 ('Social Studies', 7, 'Importance of industries|Factors deciding the location of industries|Agro-based industries|Mineral-based industries|Industrial policy and liberalisation|Industry, employment and pollution'),
 ('Social Studies', 8, 'What are service activities|Types of services|Growth of the service sector|IT and outsourcing services|Retail trade|Employment in services'),
 ('Social Studies', 9, 'Banks, deposits and loans|How banks create credit|Formal and informal sources of credit|Terms of credit: interest and collateral|Self Help Groups'),
 ('Social Studies', 10, 'Meaning of inflation|Measuring prices: WPI and CPI|Causes of price rise|Effects of inflation on different groups|Role of government in regulating prices'),
 ('Social Studies', 11, 'What is a government budget|Government expenditure|Government revenue and taxes|Direct and indirect taxes|Value added tax and GST|Fairness in taxation and tax evasion'),
 ('Social Studies', 12, 'The English Revolution|American War of Independence|French Revolution|Ideas of liberalism and nationalism|Unification of Germany and Italy'),
 ('Social Studies', 13, 'Why industrialisation began in Britain|Key inventions: textiles, steam, coal and iron|Transport: canals and railways|Conditions of workers, women and children|Urbanisation and social change|Reforms and protest'),
 ('Social Studies', 14, 'Luddism and early worker protests|Trade unions|Socialism and its thinkers|Women movements|Romanticism and other responses to industrial society'),
 ('Social Studies', 15, 'Why European powers built colonies|Latin America: conquest and independence|Asia: China and the opium wars|Africa: slave trade and partition|Effects of colonialism'),
 ('Social Studies', 16, 'Colonial forest policies and adivasis|Adivasi revolts|Decline of Indian handicrafts|Rise of modern Indian industry|Labour movements'),
 ('Social Studies', 17, 'Spread of democracy in the twentieth century|Case study: Libya|Case study: Myanmar|From military rule to democracy|What struggles for democracy have in common'),
 ('Social Studies', 18, 'Meaning of democracy|Elected representatives and free and fair elections|Universal adult franchise and equality|Rule of law and rights|Majority rule and protection of minorities|Challenges to democracy'),
 ('Social Studies', 19, 'Human rights and the Universal Declaration|Fundamental Rights in the Indian Constitution|Right to constitutional remedies and writs|Human Rights Commissions|Fundamental Duties'),
 ('Social Studies', 20, 'Status of women and the problems they face|Prohibition of child marriage|Dowry prohibition|Protection from domestic violence|Laws against sexual harassment and trafficking|Support institutions for women'),
 ('Social Studies', 21, 'Natural and human-made disasters|Types of disasters|Preparedness and mitigation|Response and first aid|Roles of government and community'),
 ('Social Studies', 22, 'Need for road safety|Traffic signs: mandatory, cautionary, informatory|Signals and road markings|Rules for pedestrians, cyclists and drivers|Driving licence and vehicle registration')
), x as (
  select c.id as chapter_id, s.ch, t.name, t.ord
  from src s
  join ae_curriculum.chapters c on c.class = 9 and c.subject = s.subject and c.chapter_no = s.ch
  cross join lateral unnest(string_to_array(s.topics, '|')) with ordinality as t(name, ord)
  where not exists (select 1 from ae_curriculum.sub_concepts sc where sc.chapter_id = c.id)
)
insert into ae_curriculum.sub_concepts (chapter_id, sub_concept_code, sub_concept_name, sequence)
select chapter_id, ch || '.' || ord, name, ord::smallint from x
on conflict (chapter_id, sub_concept_code) do nothing;

-- 2. English: three readings from the unit's parts, then the standard skills sections
with eng as (
  select c.id as chapter_id, c.chapter_no as ch, c.parts
  from ae_curriculum.chapters c
  where c.class = 9 and c.subject = 'English'
    and not exists (select 1 from ae_curriculum.sub_concepts sc where sc.chapter_id = c.id)
), readings as (
  select e.chapter_id, e.ch, 'Reading ' || (p.elem ->> 'part') || ': ' || (p.elem ->> 'title') as name, p.ord
  from eng e cross join lateral jsonb_array_elements(e.parts) with ordinality as p(elem, ord)
), skills as (
  select e.chapter_id, e.ch, s.name, 3 + s.ord as ord
  from eng e cross join lateral unnest(array['Vocabulary', 'Grammar', 'Writing', 'Study skills', 'Listening and oral activity', 'Project work']) with ordinality as s(name, ord)
)
insert into ae_curriculum.sub_concepts (chapter_id, sub_concept_code, sub_concept_name, sequence)
select chapter_id, ch || '.' || ord, name, ord::smallint from (select * from readings union all select * from skills) u
on conflict (chapter_id, sub_concept_code) do nothing;

-- 3. Telugu and Hindi: lesson-structure template (not lesson-specific)
insert into ae_curriculum.sub_concepts (chapter_id, sub_concept_code, sub_concept_name, sequence)
select c.id, c.chapter_no || '.' || s.ord, s.name, s.ord::smallint
from ae_curriculum.chapters c
cross join lateral unnest(
  case when c.subject in ('Telugu', 'Hindi') then
    array['Lesson reading and meaning', 'Poet or author and the literary form', 'Comprehension and response', 'Vocabulary', 'Grammar', 'Creative expression and writing', 'Project work']
  else
    array['Reading of the lesson', 'Summary and discussion']
  end) with ordinality as s(name, ord)
where c.class = 9
  and c.subject in ('Telugu', 'Hindi', 'Telugu (Supplementary Reader)', 'Hindi (Supplementary Reader)')
  and not exists (select 1 from ae_curriculum.sub_concepts sc where sc.chapter_id = c.id)
on conflict (chapter_id, sub_concept_code) do nothing;
