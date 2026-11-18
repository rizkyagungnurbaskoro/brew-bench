/* Brew Bench engine: mesin resep tanpa DOM. Dipakai app iOS lewat JavaScriptCore dan dites di Node. */
var BrewEngine = (function () {
  'use strict';
  function g(n) { return Math.round(n); }
  function mmss(s) { s = Math.max(0, Math.round(s)); var m = Math.floor(s / 60), r = s % 60; return m + ':' + (r < 10 ? '0' : '') + r; }
  function fmtR(R) { return '1:' + (Math.round(R * 10) / 10); }
  /* ---------- teknik tuang ---------- */
  var TECH = {
    bloom:  { name: 'Bloom', how: 'Tuang air 2 sampai 3 kali berat kopi, pastikan semua bubuk basah, lalu swirl pelan. Tunggu 30 sampai 45 detik sampai gas keluar. Beans yang baru disangrai (kurang dari 2 minggu) butuh bloom lebih lama.' },
    center: { name: 'Tuang tengah', how: 'Aliran kecil tepat di tengah bed, gooseneck rendah, sekitar 2 sampai 3 cm dari permukaan. Dipakai di tuangan terakhir supaya bed turun rata dan bubuk tidak menempel di dinding.' },
    spiral: { name: 'Spiral', how: 'Mulai dari tengah, melingkar keluar sampai sekitar tiga perempat radius, lalu kembali ke tengah. Jangan menyiram dinding filter. Jaga aliran stabil.' },
    coin:   { name: 'Coin pour', how: 'Lingkaran kecil seukuran koin di tengah. Agitasi minimal, cocok untuk Switch supaya bed tidak teraduk berlebihan saat immersion.' },
    swirl:  { name: 'Swirl', how: 'Goyang dripper melingkar 2 sampai 3 kali setelah bloom atau di akhir tuangan supaya bed rata dan tidak miring.' },
    stir:   { name: 'Aduk sendok', how: 'Satu putaran searah jarum jam dan satu berlawanan, pelan. Melepas bubuk yang menempel di dinding filter.' },
    high:   { name: 'Tuang tinggi', how: 'Angkat gooseneck sekitar 15 sampai 20 cm dengan aliran kecil dan stabil. Air jatuh lebih deras ke bed sehingga agitasi naik. Dipakai di eksperimen, bukan teknik standar.' }
  };
  var TECH_ORDER = ['bloom', 'center', 'spiral', 'coin', 'swirl', 'stir', 'high'];

  /* ---------- builder langkah ---------- */
  function pour(t, to, tech, title, note, dur) { return { kind: 'pour', t: t, to: to, tech: tech, title: title, note: note || '', dur: dur || 0 }; }
  function act(t, tech, title, note) { return { kind: 'action', t: t, tech: tech, title: title, note: note || '' }; }
  function wait(t, title, note) { return { kind: 'wait', t: t, tech: null, title: title, note: note || '' }; }
  function finalize(list) {
    var prev = 0;
    for (var i = 0; i < list.length; i++) {
      var s = list[i];
      if (s.kind === 'pour') {
        s.amt = Math.max(0, s.to - prev);
        if (!s.dur) { s.dur = Math.max(8, Math.round(s.amt / 5.5)); }
        prev = s.to;
      }
    }
    return list;
  }
  function sp(k, v, u) { return { k: k, v: String(v), u: u || '' }; }

  var SHIFT = { kuat: -1, pas: 0, ringan: 1 };
  var LIGHT_SHIFT = -4;
  var BASE_CLICKS = { classic: 108, hoffmann: 104, fourSix: 120, wbrc: 112, rao: 106, japanese: 100, switchIced: 108, latte: 96, tonic: 96, tempStep: 108, doubleBloom: 108, bypass: 106, slowSwitch: 116, highPour: 100,
    espClassic: 32, espModern: 32, espRistretto: 29, espMilk: 32, espIcedAmericano: 32, espTonic: 31, espIcedLatte: 32, espTurbo: 40, espLongPre: 33, espLowTemp: 31 };
  var LIGHT_SHIFT_E = -2;

  function dialGeneric() {
    return [
      ['Asam tajam, tipis, habis cepat', 'Halusin 3 klik. Cek waktu drawdown dulu.'],
      ['Pahit, kering, sepat', 'Kasarin 3 klik, atau turunin suhu 2°C.'],
      ['Drawdown kecepetan dari target', 'Halusin 2 sampai 3 klik.'],
      ['Drawdown kelamaan atau mampet', 'Kasarin 3 klik. Cek ada bubuk halus numpuk di dasar bed.'],
      ['Rasa flat, kurang manis', 'Naikin suhu 1 sampai 2°C, atau halusin 2 klik.']
    ];
  }

  /* ---------- resep ---------- */
  var RECIPES = [
    { id: 'classic', group: 'hot', dripper: 'V60', name: 'V60 Classic', meta: 'Dasar, seimbang',
      about: 'Resep dasar V60: tiga tuangan dengan rasio 1:16. Hasilnya bersih dan seimbang, jadi pembanding yang bagus sebelum lo coba resep lain.',
      flavor: ['bersih', 'seimbang', 'manis ringan'], best: 'Beans baru yang belum lo kenal, light sampai medium roast.',
      why: ['Bloom 3 kali berat kopi mengeluarkan gas supaya air bisa menembus bed merata.', 'Tuangan dipecah tiga supaya permukaan air stabil dan agitasi terkontrol.', 'Tuangan akhir dari tengah merapikan bed sebelum drawdown.'],
      build: function (c) {
        var R = 16 + c.shift, W = g(c.d * R), b = g(c.d * 3), temp = c.light ? 94 : 92, finish = 195;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, swirl pelan, tunggu sampai 0:45.'),
          pour(45, g(W * 0.5), 'spiral', 'Pour 1', 'Spiral dari tengah ke luar.'),
          pour(85, g(W * 0.75), 'spiral', 'Pour 2', 'Jaga permukaan air stabil, jangan sampai bed kering.'),
          pour(120, W, 'center', 'Pour 3 (akhir)', 'Pelan dari tengah supaya bed turun rata.'),
          act(finish, null, 'Selesai', 'Drawdown habis. Cek waktu total dan rasa.')
        ]);
        return {
          tagline: 'Resep dasar yang bersih dan seimbang.',
          temp: temp, hot: W, finish: finish, finishText: '3:00 – 3:30', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air', W, 'ml'), sp('Rasio', fmtR(R)), sp('Suhu', temp, '°C'), sp('Hasil ±', W - g(c.d * 2), 'ml'), sp('Waktu', '3:00 – 3:30')],
          prep: ['Bilas filter dengan air panas, buang airnya.', 'Taruh V60 di atas server dan timbangan, masukkan ' + c.d + ' g kopi, ratakan bed, nolkan timbangan.', 'Siapkan air ' + temp + '°C dan timer.'],
          extraDial: []
        };
      } },
    { id: 'hoffmann', group: 'hot', dripper: 'V60', name: 'Hoffmann Ultimate', meta: 'Standar slow bar',
      about: 'Versi James Hoffmann: dua tuangan besar, lalu aduk dan swirl untuk meratakan bed. Konsisten dan tidak ribet, makanya banyak dipakai di slow bar.',
      flavor: ['manis', 'terang', 'bersih'], best: 'Light roast dengan air nyaris mendidih.',
      why: ['Bloom 2 kali berat kopi lalu langsung swirl membasahi bubuk merata.', 'Dua tuangan besar mengurangi variasi akibat teknik tuang.', 'Aduk dan swirl melepas bubuk di dinding dan meratakan bed, jadi ekstraksi lebih merata.'],
      build: function (c) {
        var R = 16.67 + c.shift, W = g(c.d * R), b = g(c.d * 2), temp = c.light ? 96 : 93, finish = 210;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, langsung swirl, tunggu sampai 0:45.'),
          pour(45, g(W * 0.6), 'spiral', 'Pour 1 (sampai 60%)', 'Tuang pelan, selesai sebelum 1:15.', 30),
          pour(75, W, 'spiral', 'Pour 2 (akhir)', 'Sisa air, lebih lembut dari pour 1.', 30),
          act(110, 'stir', 'Aduk', 'Sekali searah jarum jam, sekali berlawanan.'),
          act(120, 'swirl', 'Swirl akhir', '2 sampai 3 kali supaya bed rata.'),
          act(finish, null, 'Selesai', 'Bed harus datar. Cek waktu total dan rasa.')
        ]);
        return {
          tagline: 'Dua tuangan, satu aduk, satu swirl.',
          temp: temp, hot: W, finish: finish, finishText: '3:00 – 3:30', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air', W, 'ml'), sp('Rasio', fmtR(R)), sp('Suhu', temp, '°C'), sp('Hasil ±', W - g(c.d * 2), 'ml'), sp('Waktu', '3:00 – 3:30')],
          prep: ['Bilas filter dan panaskan V60 dan server.', 'Masukkan ' + c.d + ' g kopi, buat cekungan kecil di tengah bed dengan jari.', 'Nolkan timbangan. Air ' + temp + '°C.'],
          extraDial: [['Bed miring atau tidak rata di akhir', 'Swirl lebih lama setelah aduk, dan tuang pour 2 lebih lembut.']]
        };
      } },
    { id: 'fourSix', group: 'hot', dripper: 'V60', name: '4:6 Method', meta: 'Atur manis vs asam',
      about: 'Metode Tetsu Kasuya, juara World Brewers Cup 2016. Total air dibagi 40% dan 60%. Dua tuangan awal mengatur manis dan asam, tiga tuangan akhir mengatur kekuatan.',
      flavor: ['bisa diatur', 'manis', 'body sedang'], best: 'Saat lo mau ngatur rasa tanpa ganti grind.',
      why: ['Pour 1 lebih kecil dari pour 2 bikin lebih manis, lebih besar bikin lebih cerah.', 'Makin sedikit pecahan di 60% terakhir, makin ringan hasilnya.', 'Grind kasar dan jeda 45 detik bikin hasilnya gampang diulang.'],
      build: function (c) {
        var R = 15 + c.shift, W = g(c.d * R), f40 = g(W * 0.4), a = g(f40 / 2), rest = W - f40, each = g(rest / 3), temp = c.light ? 93 : 91, finish = 225;
        var steps = finalize([
          pour(0, a, 'spiral', 'Pour 1 (40%)', 'Sekaligus bloom. Tunggu bed hampir kering.'),
          pour(45, f40, 'spiral', 'Pour 2 (40%)', 'Dua tuangan awal menentukan keseimbangan manis dan asam.'),
          pour(90, f40 + each, 'spiral', 'Pour 3 (60%)', 'Tiga tuangan terakhir menentukan kekuatan.'),
          pour(135, f40 + 2 * each, 'spiral', 'Pour 4 (60%)', 'Tunggu bed hampir kering sebelum tuang.'),
          pour(180, W, 'spiral', 'Pour 5 (akhir)', 'Tuangan terakhir. Biarkan drawdown habis.'),
          act(finish, null, 'Selesai', 'Cek waktu total dan rasa.')
        ]);
        var small = g(f40 * 0.42), big = g(f40 * 0.58);
        return {
          tagline: '40% air atur rasa, 60% atur kekuatan.',
          temp: temp, hot: W, finish: finish, finishText: '3:30 – 4:00', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air', W, 'ml'), sp('Rasio', fmtR(R)), sp('Suhu', temp, '°C'), sp('Hasil ±', W - g(c.d * 2), 'ml'), sp('Waktu', '3:30 – 4:00')],
          prep: ['Bilas filter, buang airnya.', 'Masukkan ' + c.d + ' g kopi, ratakan bed, nolkan timbangan.', 'Lima tuangan dengan jeda 45 detik. Air ' + temp + '°C.'],
          extraDial: [
            ['Terlalu asam', 'Kecilin pour 1: ' + small + ' g lalu ' + (f40 - small) + ' g. Total 40% tetap ' + f40 + ' g.'],
            ['Kurang cerah, manis tapi datar', 'Besarin pour 1: ' + big + ' g lalu ' + (f40 - big) + ' g.'],
            ['Terlalu kuat', 'Ganti tiga pour terakhir jadi dua pour @ ' + g(rest / 2) + ' g.']
          ]
        };
      } },
    { id: 'wbrc', group: 'hot', dripper: 'V60', name: 'WBrC 2024 (Wölfl)', meta: 'Juara dunia, adaptasi',
      about: 'Adaptasi resep juara World Brewers Cup 2024 dari Martin Wölfl ke V60. Empat tuangan cepat. Aslinya memakai grind halus (sekitar 490 µm) di Orea V4 yang menguras air lebih cepat dari V60.',
      flavor: ['manis', 'kompleks', 'jernih'], best: 'Beans spesial: light roast yang floral dan fruity.',
      why: ['Tuangan awal kecil lalu membesar, tuangan terakhir paling banyak.', 'Suhu 93°C menjaga manis tanpa sepat.', 'Di V60 waktunya lebih lama dari Orea V4, jadi grind dibuat lebih kasar dari patokan juara.'],
      build: function (c) {
        var R = 15.9 + c.shift, W = g(c.d * R), temp = c.light ? 93 : 92, finish = 180;
        var steps = finalize([
          pour(0, g(W * 60 / 270), 'bloom', 'Pour 1 (bloom)', 'Basahi semua bubuk dan swirl pelan.'),
          pour(40, g(W * 120 / 270), 'spiral', 'Pour 2', 'Spiral dari tengah ke luar.'),
          pour(80, g(W * 170 / 270), 'spiral', 'Pour 3', 'Lebih pelan dari pour 2.'),
          pour(120, W, 'center', 'Pour 4 (akhir)', 'Tuangan terbesar, pelan dan dari tengah.'),
          act(finish, null, 'Selesai', 'Di V60 drawdown lebih lama dari resep aslinya, itu normal.')
        ]);
        return {
          tagline: 'Empat tuangan cepat dari juara dunia 2024.',
          temp: temp, hot: W, finish: finish, finishText: '2:45 – 3:15', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air', W, 'ml'), sp('Rasio', fmtR(R)), sp('Suhu', temp, '°C'), sp('Hasil ±', W - g(c.d * 2), 'ml'), sp('Waktu', '2:45 – 3:15')],
          prep: ['Bilas filter dan panaskan V60 dan server.', 'Masukkan ' + c.d + ' g kopi, ratakan bed, nolkan timbangan.', 'Empat tuangan di 0:00, 0:40, 1:20, 2:00. Air ' + temp + '°C.'],
          extraDial: [['Terlalu lama di V60', 'Kasarin 3 klik. Target selesai sekitar 3:00, bukan 2:20 seperti di Orea.']]
        };
      } },
    { id: 'rao', group: 'hot', dripper: 'V60', name: 'Single Pour (gaya Rao)', meta: 'Satu tuangan stabil',
      about: 'Gaya Scott Rao: bloom, lalu satu tuangan panjang yang stabil, ditutup dengan Rao spin. Cuma sedikit variabel yang harus lo kontrol, jadi mudah diulang.',
      flavor: ['body penuh', 'manis', 'jernih'], best: 'Kalau lo mau teknik paling sederhana tapi konsisten.',
      why: ['Satu tuangan stabil menjaga permukaan air tetap tinggi, agitasinya merata.', 'Rao spin memutar dripper untuk meratakan bed sebelum drawdown.', 'Suhu tinggi (94 sampai 96°C) menarik manis dari light roast.'],
      build: function (c) {
        var R = 16.5 + c.shift, W = g(c.d * R), b = g(c.d * 3), temp = c.light ? 96 : 94, finish = 210;
        var pd = Math.round((W - b) / 4.5);
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, aduk atau swirl pelan, tunggu sampai 0:45.'),
          pour(45, W, 'spiral', 'Satu tuangan stabil', 'Tuang terus tanpa putus, aliran sekitar 4 sampai 5 g per detik.', pd),
          act(45 + pd + 5, 'swirl', 'Rao spin', 'Putar dripper pelan satu sampai dua kali supaya bed rata.'),
          act(finish, null, 'Selesai', 'Bed harus datar. Cek waktu total dan rasa.')
        ]);
        return {
          tagline: 'Bloom, satu tuangan panjang, lalu spin.',
          temp: temp, hot: W, finish: finish, finishText: '3:00 – 3:30', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air', W, 'ml'), sp('Rasio', fmtR(R)), sp('Suhu', temp, '°C'), sp('Hasil ±', W - g(c.d * 2), 'ml'), sp('Waktu', '3:00 – 3:30')],
          prep: ['Bilas filter dengan air panas, buang airnya.', 'Masukkan ' + c.d + ' g kopi, ratakan bed, nolkan timbangan.', 'Air ' + temp + '°C. Kunci di tuangan panjang: aliran kecil dan tidak putus.'],
          extraDial: [['Aliran putus-putus atau terlalu deras', 'Latih aliran 4 sampai 5 g per detik. Kalau tangan lo goyang, pegang gooseneck lebih dekat ke badan.']]
        };
      } },
    { id: 'japanese', group: 'iced', dripper: 'V60', name: 'Japanese Iced', meta: 'Flash chill, cerah',
      about: 'Seduh panas langsung ke es. Kopi mendingin seketika dan aroma volatil tertahan, hasilnya cerah dan jernih. Es adalah bagian dari rasio.',
      flavor: ['cerah', 'jernih', 'aromatik'], best: 'Light roast fruity seperti Ethiopia dan Kenya.',
      why: ['Sekitar 62% air disiram panas, sisanya sebagai es di server.', 'Seduh lebih pekat dari biasa, lalu es mengencerkan ke sekitar 1:16.', 'Pendinginan langsung menahan aroma dan menjaga keasaman tetap segar.'],
      build: function (c) {
        var R = 16 + c.shift, total = g(c.d * R), hot = g(total * 0.625), ice = total - hot, b = g(c.d * 3), temp = c.light ? 94 : 92, finish = 195;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, swirl pelan, tunggu sampai 0:40.'),
          pour(40, g(hot * 0.6), 'spiral', 'Pour 1', 'Spiral dari tengah ke luar.'),
          pour(80, hot, 'spiral', 'Pour 2 (akhir)', 'Tuang pelan dari tengah. Kopi langsung jatuh ke es.'),
          act(finish, 'swirl', 'Selesai', 'Angkat dripper, swirl server, tuang ke gelas dengan es.')
        ]);
        return {
          tagline: 'Air panas langsung jatuh ke es.',
          temp: temp, hot: hot, finish: finish, finishText: '2:45 – 3:15', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air panas', hot, 'ml'), sp('Es', ice, 'g'), sp('Rasio total', fmtR(R)), sp('Suhu', temp, '°C'), sp('Hasil ±', hot - g(c.d * 2) + ice, 'ml'), sp('Waktu', '2:45 – 3:15')],
          prep: ['Timbang ' + ice + ' g es dan taruh di server.', 'Pasang V60 di atas server, bilas filter, buang air bilasan.', 'Masukkan ' + c.d + ' g kopi dan nolkan timbangan di atas server berisi es.', 'Air ' + temp + '°C.'],
          extraDial: [['Terlalu encer', 'Kurangi es 10 g di server, atau naikkan dosis 1 sampai 2 g.']]
        };
      } },
    { id: 'switchIced', group: 'iced', dripper: 'Switch', name: 'Switch Hybrid Iced', meta: 'Manis, body penuh',
      about: 'Bloom dan rendam dengan switch tertutup, lalu buka dan biarkan drip ke es. Perpaduan immersion (manis, body) dan percolation (jernih).',
      flavor: ['manis', 'body penuh', 'jernih'], best: 'Light roast yang terasa tipis di V60 biasa.',
      why: ['Switch tertutup membuat semua bubuk terendam merata, tidak tergantung teknik tuang.', 'Light roast direndam lebih lama karena bubuknya lebih padat.', 'Setelah dibuka, kopi drip ke es dan langsung dingin.'],
      build: function (c) {
        var R = 16.7 + c.shift, total = g(c.d * R), hot = g(total * 0.6), ice = total - hot, b = g(c.d * 3), temp = c.light ? 94 : 92;
        var tOpen = c.light ? 135 : 120, finish = tOpen + 75;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom (switch tutup)', 'Basahi semua bubuk, swirl pelan, tunggu sampai 0:40.'),
          pour(40, hot, 'coin', 'Pour sisa air (switch tutup)', 'Lingkaran kecil di tengah. Semua air tertahan di dalam.')
        ]);
        var endPour = steps[1].t + steps[1].dur;
        steps.push(wait(endPour, 'Steep', 'Biarkan terendam. Light roast direndam lebih lama.'));
        steps.push(act(tOpen - 15, 'stir', 'Aduk', 'Dua kali searah jarum jam, dua kali berlawanan, pelan.'));
        steps.push(act(tOpen, null, 'Buka switch', 'Semua kopi drip langsung ke es.'));
        steps.push(act(finish, 'swirl', 'Selesai', 'Swirl server, tuang ke gelas dengan es.'));
        for (var i = 0; i < steps.length; i++) { if (steps[i].t < tOpen) { steps[i].sw = 'tutup'; } else if (steps[i].t === tOpen) { steps[i].sw = 'buka'; } }
        return {
          tagline: 'Rendam dulu, buka, drip ke es.',
          temp: temp, hot: hot, finish: finish, finishText: mmss(finish - 15) + ' – ' + mmss(finish + 15),
          bands: [{ from: endPour, to: tOpen, label: 'steep' }], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air panas', hot, 'ml'), sp('Es', ice, 'g'), sp('Rasio total', fmtR(R)), sp('Suhu', temp, '°C'), sp('Buka switch', mmss(tOpen)), sp('Waktu', mmss(finish - 15) + ' – ' + mmss(finish + 15))],
          prep: ['Tutup switch. Bilas filter, buang air bilasan.', 'Taruh ' + ice + ' g es di server, pasang Switch di atasnya.', 'Masukkan ' + c.d + ' g kopi dan nolkan timbangan. Air ' + temp + '°C.'],
          extraDial: [
            ['Tipis atau kurang manis', 'Tambah steep 15 detik, atau halusin 2 klik.'],
            ['Pahit atau berat', 'Kurangi steep 15 detik, atau kasarin 3 klik.']
          ]
        };
      } },
    { id: 'latte', group: 'iced', dripper: 'V60', name: 'Iced Latte Konsentrat', meta: 'Pekat + susu',
      about: 'Konsentrat 1:8 diseduh langsung ke susu dan es. Cukup pekat supaya rasa kopi tidak hilang di susu.',
      flavor: ['kuat', 'creamy', 'manis'], best: 'Medium roast cokelat atau karamel.',
      why: ['Rasio 1:8 menghasilkan konsentrat yang tahan terhadap susu.', 'Suhu air sedikit lebih rendah meredam pahit saat bercampur susu.', 'Susu dan es sudah di gelas, jadi konsentrat langsung dingin dan tercampur.'],
      build: function (c) {
        var R = 8 + c.shift, hot = g(c.d * R), ice = g(c.d * 5), milk = g(c.d * 5), b = g(c.d * 2.5), temp = c.light ? 92 : 90, finish = 165;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, tunggu sampai 0:40.'),
          pour(40, g(hot * 0.55), 'spiral', 'Pour 1', 'Spiral pelan.'),
          pour(75, hot, 'center', 'Pour 2 (akhir)', 'Tuang dari tengah. Konsentratnya pekat, itu normal.'),
          act(finish, null, 'Selesai', 'Biarkan berlapis, atau aduk pelan dari bawah ke atas.')
        ]);
        return {
          tagline: 'Konsentrat 1:8 ke susu dan es.',
          temp: temp, hot: hot, finish: finish, finishText: '2:15 – 3:00', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air panas', hot, 'ml'), sp('Susu', milk, 'g'), sp('Es', ice, 'g'), sp('Rasio seduh', fmtR(R)), sp('Suhu', temp, '°C'), sp('Waktu', '2:15 – 3:00')],
          prep: ['Isi gelas dengan ' + ice + ' g es dan ' + milk + ' g susu dingin.', 'Taruh gelas di timbangan, V60 di atasnya, bilas filter. Nolkan timbangan setelah es dan susu masuk.', 'Masukkan ' + c.d + ' g kopi. Air ' + temp + '°C.'],
          extraDial: [['Kopi hilang ditelan susu', 'Kurangi susu 20 g, atau pilih kekuatan Kuat (1:7).']]
        };
      } },
    { id: 'tonic', group: 'iced', dripper: 'V60', name: 'Coffee Tonic', meta: 'Segar, berkarbonasi',
      about: 'Konsentrat V60 dituang ke tonic water dan es. Segar, ada sedikit pahit manis, cocok buat cuaca panas.',
      flavor: ['segar', 'spritzy', 'cerah'], best: 'Light roast fruity atau citrus, misalnya Ethiopia dan Kenya.',
      why: ['Konsentrat 1:8 supaya rasa kopi tidak hilang di tonic.', 'Tonic dan es sudah di gelas, kopi menetes di atasnya jadi berlapis.', 'Jangan diaduk keras supaya karbonasinya tetap hidup.'],
      build: function (c) {
        var R = 8 + c.shift, hot = g(c.d * R), tonic = g(c.d * 7), ice = g(c.d * 5), b = g(c.d * 2.5), temp = c.light ? 94 : 92, finish = 165;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, tunggu sampai 0:40.'),
          pour(40, g(hot * 0.55), 'spiral', 'Pour 1', 'Spiral pelan.'),
          pour(75, hot, 'center', 'Pour 2 (akhir)', 'Tuang dari tengah. Konsentratnya pekat, itu normal.'),
          act(finish, null, 'Selesai', 'Jangan diaduk keras. Minum selagi gelembungnya masih ada.')
        ]);
        return {
          tagline: 'Konsentrat V60 di atas tonic dan es.',
          temp: temp, hot: hot, finish: finish, finishText: '2:15 – 3:00', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air panas', hot, 'ml'), sp('Tonic', tonic, 'g'), sp('Es', ice, 'g'), sp('Rasio seduh', fmtR(R)), sp('Suhu', temp, '°C'), sp('Waktu', '2:15 – 3:00')],
          prep: ['Isi gelas dengan ' + ice + ' g es dan ' + tonic + ' g tonic water dingin.', 'Taruh gelas di timbangan, V60 di atasnya, bilas filter. Nolkan timbangan setelah es dan tonic masuk.', 'Masukkan ' + c.d + ' g kopi. Air ' + temp + '°C.'],
          extraDial: [['Terlalu pahit di tonic', 'Pakai light roast, atau kurangi dosis 1 sampai 2 g. Hindari medium roast gelap.']]
        };
      } },
    { id: 'tempStep', group: 'hot', exp: true, dripper: 'V60', name: 'Temp Stepping', meta: 'Panas dulu, lalu dingin',
      about: 'Eksperimen: air panas di awal, lebih dingin di akhir. Langkahnya sama dengan V60 Classic, yang beda hanya suhu air per tuangan.',
      hypo: 'Air panas di awal menarik manis dan aroma, air yang lebih dingin di akhir menahan pahit dan sepat yang biasanya keluar belakangan.',
      watch: ['Seduh V60 Classic dulu dengan beans dan klik yang sama sebagai pembanding.', 'Cek apakah pahit di ujung rasa berkurang dan manisnya tetap sama.'], compare: 'classic',
      build: function (c) {
        var R = 16 + c.shift, W = g(c.d * R), b = g(c.d * 3), t1 = c.light ? 96 : 94, t2 = t1 - 8, finish = 195;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Air ' + t1 + '°C. Basahi semua bubuk, swirl pelan.'),
          pour(45, g(W * 0.5), 'spiral', 'Pour 1', 'Masih air ' + t1 + '°C.'),
          pour(85, g(W * 0.75), 'spiral', 'Pour 2', 'Ganti ke air ' + t2 + '°C.'),
          pour(120, W, 'center', 'Pour 3 (akhir)', 'Air ' + t2 + '°C, pelan dari tengah.'),
          act(finish, null, 'Selesai', 'Catat apakah pahit di ujung rasa berkurang.')
        ]);
        steps[0].temp = t1; steps[1].temp = t1; steps[2].temp = t2; steps[3].temp = t2;
        return {
          tagline: 'V60 Classic dengan dua suhu air.',
          temp: t1, hot: W, finish: finish, finishText: '3:00 – 3:30', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air', W, 'ml'), sp('Rasio', fmtR(R)), sp('Suhu', t1 + ' → ' + t2, '°C'), sp('Hasil ±', W - g(c.d * 2), 'ml'), sp('Waktu', '3:00 – 3:30')],
          prep: ['Siapkan dua kettle: ' + t1 + '°C dan ' + t2 + '°C. Kalau cuma satu, tambah sedikit air suhu ruang setelah pour 1.', 'Bilas filter, masukkan ' + c.d + ' g kopi, ratakan bed, nolkan timbangan.'],
          extraDial: [['Hasil beda jauh dari V60 Classic', 'Wajar. Ubah satu hal saja berikutnya: coba selisih suhu 5°C, bukan 8°C.']]
        };
      } },
    { id: 'doubleBloom', group: 'hot', exp: true, dripper: 'V60', name: 'Double Bloom', meta: 'Dua tahap, beans segar',
      about: 'Eksperimen: bloom dua tahap untuk beans yang masih segar. Variasi V60 Classic dengan satu tahap tambahan di awal.',
      hypo: 'Beans segar (kurang dari 2 minggu setelah roast) menahan banyak gas. Dua tahap bloom memberi waktu lebih untuk gas keluar, jadi air masuk lebih merata dan channeling berkurang.',
      watch: ['Bandingkan dengan V60 Classic, beans yang sama.', 'Total waktu biasanya memanjang 20 sampai 30 detik. Cek apakah bed lebih rata dan rasa lebih manis.'], compare: 'classic',
      build: function (c) {
        var R = 16 + c.shift, W = g(c.d * R), b1 = g(c.d * 2), b2 = g(c.d * 4), temp = c.light ? 94 : 92, finish = 225;
        var steps = finalize([
          pour(0, b1, 'bloom', 'Bloom 1', 'Basahi semua bubuk, swirl, tunggu sampai 0:30.'),
          pour(30, b2, 'bloom', 'Bloom 2', 'Tambah air kecil, swirl lagi, tunggu sampai 1:00.'),
          pour(60, g(W * 0.55), 'spiral', 'Pour 1', 'Spiral dari tengah ke luar.'),
          pour(100, g(W * 0.8), 'spiral', 'Pour 2', 'Jaga permukaan air stabil.'),
          pour(130, W, 'center', 'Pour 3 (akhir)', 'Pelan dari tengah supaya bed turun rata.'),
          act(finish, null, 'Selesai', 'Cek waktu total, kerataan bed, dan rasa.')
        ]);
        return {
          tagline: 'V60 Classic dengan bloom dua tahap.',
          temp: temp, hot: W, finish: finish, finishText: '3:15 – 3:45', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air', W, 'ml'), sp('Rasio', fmtR(R)), sp('Suhu', temp, '°C'), sp('Bloom', '2 tahap'), sp('Waktu', '3:15 – 3:45')],
          prep: ['Bilas filter, masukkan ' + c.d + ' g kopi, ratakan bed, nolkan timbangan.', 'Air ' + temp + '°C. Paling cocok untuk beans 3 sampai 14 hari setelah roast.'],
          extraDial: [['Drawdown jadi jauh lebih lama', 'Kasarin 3 klik. Dua bloom menambah waktu kontak.']]
        };
      } },
    { id: 'bypass', group: 'hot', exp: true, dripper: 'V60', name: 'Bypass V60', meta: 'Seduh pekat, lalu encerkan',
      about: 'Eksperimen: seduh lebih pekat (1:13), lalu tambah air panas langsung ke server di akhir. Total air hampir sama dengan V60 Classic.',
      hypo: 'Bed yang lebih tebal terhadap air bisa mengekstrak lebih rata, sedangkan air bypass hanya mengencerkan tanpa menambah ekstraksi. Hasilnya diharapkan lebih bersih dan manis.',
      watch: ['Bandingkan dengan V60 Classic, beans dan klik yang sama.', 'Cek apakah rasa lebih bersih dan manis, atau malah terasa encer.'], compare: 'classic',
      build: function (c) {
        var Rb = 13 + c.shift, Wb = g(c.d * Rb), by = g(c.d * 3.5), W = Wb + by, b = g(c.d * 3), temp = c.light ? 94 : 92, finish = 180;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, swirl pelan, tunggu sampai 0:40.'),
          pour(40, g(Wb * 0.55), 'spiral', 'Pour 1', 'Spiral dari tengah ke luar.'),
          pour(80, Wb, 'center', 'Pour 2 (akhir seduh)', 'Pelan dari tengah. Ini air seduh terakhir.'),
          act(finish, 'swirl', 'Tambah bypass', 'Tuang ' + by + ' g air ' + temp + '°C langsung ke server, lalu aduk pelan.')
        ]);
        return {
          tagline: 'Seduh pekat, encerkan di akhir.',
          temp: temp, hot: Wb, finish: finish, finishText: '2:30 – 3:00', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air seduh', Wb, 'ml'), sp('Bypass', by, 'ml'), sp('Total air', W, 'ml'), sp('Rasio seduh', fmtR(Rb)), sp('Suhu', temp, '°C'), sp('Waktu', '2:30 – 3:00')],
          prep: ['Bilas filter, masukkan ' + c.d + ' g kopi, ratakan bed, nolkan timbangan.', 'Siapkan ' + by + ' g air ' + temp + '°C terpisah untuk bypass di akhir.'],
          extraDial: [['Terasa encer setelah bypass', 'Kurangi bypass jadi ' + g(c.d * 2.5) + ' ml, atau kasarin 2 klik supaya seduhnya lebih lancar.']]
        };
      } },
    { id: 'slowSwitch', group: 'iced', exp: true, dripper: 'Switch', name: 'Slow Steep Switch', meta: 'Steep panjang, grind kasar',
      about: 'Eksperimen: steep Switch jauh lebih lama dengan grind lebih kasar. Variasi dari Switch Hybrid Iced.',
      hypo: 'Grind lebih kasar dan steep 4 sampai 4,5 menit memberi ekstraksi pelan yang menekan sepat. Body dan manis naik, kejernihan turun.',
      watch: ['Bandingkan dengan Switch Hybrid Iced, beans sama.', 'Cek apakah body lebih tebal dan aroma jadi lebih tumpul.'], compare: 'switchIced',
      build: function (c) {
        var R = 16.7 + c.shift, total = g(c.d * R), hot = g(total * 0.6), ice = total - hot, b = g(c.d * 3), temp = c.light ? 94 : 92;
        var tOpen = c.light ? 270 : 240, finish = tOpen + 80;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom (switch tutup)', 'Basahi semua bubuk, swirl pelan, tunggu sampai 0:40.'),
          pour(40, hot, 'coin', 'Pour sisa air (switch tutup)', 'Lingkaran kecil di tengah. Semua air tertahan di dalam.')
        ]);
        var endPour = steps[1].t + steps[1].dur;
        steps.push(wait(endPour, 'Steep lama', 'Jangan diutak-atik. Siapkan timer, ini fase terpanjang.'));
        steps.push(act(tOpen - 20, 'stir', 'Aduk', 'Dua kali searah jarum jam, dua kali berlawanan, pelan.'));
        steps.push(act(tOpen, null, 'Buka switch', 'Semua kopi drip langsung ke es.'));
        steps.push(act(finish, 'swirl', 'Selesai', 'Swirl server, tuang ke gelas dengan es.'));
        for (var i = 0; i < steps.length; i++) { if (steps[i].t < tOpen) { steps[i].sw = 'tutup'; } else if (steps[i].t === tOpen) { steps[i].sw = 'buka'; } }
        return {
          tagline: 'Switch Hybrid dengan steep 4 menit.',
          temp: temp, hot: hot, finish: finish, finishText: mmss(finish - 15) + ' – ' + mmss(finish + 15),
          bands: [{ from: endPour, to: tOpen, label: 'steep lama' }], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air panas', hot, 'ml'), sp('Es', ice, 'g'), sp('Rasio total', fmtR(R)), sp('Suhu', temp, '°C'), sp('Buka switch', mmss(tOpen)), sp('Waktu', mmss(finish - 15) + ' – ' + mmss(finish + 15))],
          prep: ['Tutup switch. Bilas filter, buang air bilasan.', 'Taruh ' + ice + ' g es di server, pasang Switch di atasnya.', 'Masukkan ' + c.d + ' g kopi dan nolkan timbangan. Air ' + temp + '°C.'],
          extraDial: [['Hasil terlalu datar atau tumpul', 'Kurangi steep 30 detik, atau halusin 3 klik.']]
        };
      } },
    { id: 'highPour', group: 'iced', exp: true, dripper: 'V60', name: 'High Pour Japanese', meta: 'Tuang tinggi, agitasi naik',
      about: 'Eksperimen: Japanese Iced dengan tuangan dari ketinggian lebih tinggi untuk agitasi lebih kuat. Grind dan takaran sama dengan resep dasarnya.',
      hypo: 'Light roast yang padat sulit terekstrak di waktu singkat. Tuangan tinggi menambah agitasi tanpa harus memperhalus grind.',
      watch: ['Bandingkan dengan Japanese Iced di klik yang sama.', 'Cek apakah manis naik atau malah pahit, dan lihat waktu drawdown.'], compare: 'japanese',
      build: function (c) {
        var R = 16 + c.shift, total = g(c.d * R), hot = g(total * 0.625), ice = total - hot, b = g(c.d * 3), temp = c.light ? 94 : 92, finish = 195;
        var steps = finalize([
          pour(0, b, 'bloom', 'Bloom', 'Basahi semua bubuk, swirl pelan, tunggu sampai 0:40.'),
          pour(40, g(hot * 0.6), 'high', 'Pour 1 (tinggi)', 'Gooseneck sekitar 15 sampai 20 cm, aliran kecil dan stabil.'),
          pour(80, hot, 'high', 'Pour 2 (tinggi, akhir)', 'Tetap tinggi, aliran stabil. Kopi langsung jatuh ke es.'),
          act(finish, 'swirl', 'Selesai', 'Swirl server, tuang ke gelas dengan es. Catat rasanya.')
        ]);
        return {
          tagline: 'Japanese Iced dengan tuangan tinggi.',
          temp: temp, hot: hot, finish: finish, finishText: '2:45 – 3:15', bands: [], steps: steps,
          specs: [sp('Kopi', c.d, 'g'), sp('Air panas', hot, 'ml'), sp('Es', ice, 'g'), sp('Rasio total', fmtR(R)), sp('Suhu', temp, '°C'), sp('Hasil ±', hot - g(c.d * 2) + ice, 'ml'), sp('Waktu', '2:45 – 3:15')],
          prep: ['Timbang ' + ice + ' g es dan taruh di server.', 'Pasang V60 di atas server, bilas filter, buang air bilasan.', 'Masukkan ' + c.d + ' g kopi dan nolkan timbangan. Air ' + temp + '°C.'],
          extraDial: [['Pahit atau sepat', 'Tuang lebih rendah di pour 2, atau kasarin 3 klik.']]
        };
      } },

    /* ---------- ESPRESSO ---------- */
    { id: 'espClassic', kind: 'espresso', group: 'hot', baseR: 2, dripper: 'Espresso', name: 'Espresso Klasik 1:2', meta: 'Standar, seimbang',
      about: 'Resep acuan espresso: rasio 1:2 dalam 25 sampai 30 detik pada 9 bar dan sekitar 93°C. Seimbang antara manis, asam, dan pahit, jadi titik awal dial-in yang paling aman.',
      flavor: ['seimbang', 'manis', 'body tebal'], best: 'Medium roast cokelat atau karamel, dan basis minuman susu.',
      why: ['1:2 adalah titik tengah antara konsentrasi dan ekstraksi, jadi patokan paling aman.', 'Waktu 25 sampai 30 detik cukup lama menarik gula tanpa menarik pahit berlebih.', 'Pre-infusion singkat membasahi puck merata sebelum tekanan penuh.'],
      build: function (c) {
        return espBuild(c, { tagline: 'Rasio 1:2, 25 sampai 30 detik.', pre: 5, time: 28, tmin: 25, tmax: 30, tM: 93, tL: 94 });
      } },
    { id: 'espModern', kind: 'espresso', group: 'hot', baseR: 2.5, dripper: 'Espresso', name: 'Espresso Modern Light 1:2.5', meta: 'Light roast, cerah',
      about: 'Untuk light roast padat: rasio lebih panjang (1:2,5), suhu lebih tinggi, dan waktu sedikit lebih lama supaya gula keluar dan asam tidak menusuk.',
      flavor: ['cerah', 'manis buah', 'jernih'], best: 'Ethiopia natural atau washed, dan Colombia anaerobic.',
      why: ['Light roast padat sulit terekstrak, jadi air lebih banyak menarik senyawa manis yang lebih sulit larut.', 'Suhu 94 sampai 95°C membantu ekstraksi tanpa mematikan aroma.', 'Waktu lebih panjang dan pre-infusion memberi puck waktu basah merata.'],
      build: function (c) {
        return espBuild(c, { tagline: 'Light roast, 1:2,5 dalam 28 sampai 36 detik.', pre: 6, time: 32, tmin: 28, tmax: 36, tM: 94, tL: 95 });
      } },
    { id: 'espRistretto', kind: 'espresso', group: 'hot', baseR: 1.3, dripper: 'Espresso', name: 'Ristretto 1:1.3', meta: 'Pendek, pekat, manis',
      about: 'Shot pendek dan kental. Air lebih sedikit, jadi yang keluar kebanyakan gula dan senyawa larut cepat, tanpa pahit akhir.',
      flavor: ['kental', 'manis pekat', 'intens'], best: 'Medium roast untuk minuman susu, atau kalau lo suka shot intens.',
      why: ['Air sedikit berhenti sebelum senyawa pahit ikut keluar.', 'Grind sedikit lebih halus menahan aliran supaya shot tetap 20 sampai 25 detik.', 'Pada light roast hasilnya bisa terlalu asam, jadi ini lebih cocok untuk medium roast.'],
      build: function (c) {
        return espBuild(c, { tagline: 'Pendek dan pekat, 20 sampai 25 detik.', pre: 5, time: 23, tmin: 20, tmax: 25, tM: 93, tL: 94,
          extraDial: function (c2, y) { return [['Terlalu asam', 'Naikkan hasil jadi ' + g(c2.d * 1.6) + ' g, atau kembali ke Espresso Klasik 1:2.']]; } });
      } },
    { id: 'espMilk', kind: 'espresso', group: 'hot', baseR: 2, dripper: 'Espresso', name: 'Flat White dan Latte', meta: 'Shot untuk susu',
      about: 'Shot yang dirancang bertahan di susu: medium roast, 1:2, cukup pekat supaya rasa kopi tidak hilang. Takaran susu ikut menyesuaikan dosis.',
      flavor: ['karamel', 'creamy', 'manis'], best: 'Medium roast cokelat atau karamel, dengan susu sapi dingin.',
      why: ['Susu memangkas asam dan menyamarkan aroma, jadi shot harus cukup pekat.', 'Medium roast menghasilkan cokelat dan karamel yang cocok dengan susu.', 'Rasio 1:2 menjaga body supaya tidak tenggelam.'],
      build: function (c) {
        return espBuild(c, { tagline: 'Shot 1:2 untuk flat white atau latte.', pre: 6, time: 29, tmin: 26, tmax: 32, tM: 93, tL: 94,
          specs: function (y) { return [sp('Susu flat white', g(y * 3.5), 'ml'), sp('Susu latte', g(y * 5.5), 'ml')]; },
          prepExtra: ['Siapkan susu dingin dan steam sampai sekitar 60°C sebelum shot jadi.'],
          finalNote: 'Tuang susu steamed ke shot, ' + 'sekitar 3,5 kali berat shot untuk flat white atau 5,5 kali untuk latte.' });
      } },
    { id: 'espIcedAmericano', kind: 'espresso', group: 'iced', baseR: 2, dripper: 'Espresso', name: 'Iced Americano', meta: 'Ringan dan segar',
      about: 'Shot double dituang ke air dingin dan es. Bersih, ringan, dan gampang diminum di cuaca panas.',
      flavor: ['segar', 'ringan', 'bersih'], best: 'Light atau medium roast dengan notes buah atau cokelat.',
      why: ['Air dan es sudah dingin di gelas, jadi shot langsung diencerkan dan aroma tidak hilang.', 'Rasio shot 1:2 ditambah air sekitar 3 kali berat shot menghasilkan cup yang masih punya body.', 'Tuang shot ke air, bukan sebaliknya, supaya crema tidak pecah di es.'],
      build: function (c) {
        return espBuild(c, { tagline: 'Shot double ke air dingin dan es.', pre: 5, time: 28, tmin: 25, tmax: 30, tM: 93, tL: 94,
          specs: function (y) { return [sp('Air dingin', g(y * 3.3), 'ml'), sp('Es', g(c.d * 5), 'g')]; },
          prepExtra: ['Isi gelas dengan es dan air dingin sebelum shot.'],
          finalNote: 'Tuang shot ke gelas berisi air dingin dan es.' });
      } },
    { id: 'espTonic', kind: 'espresso', group: 'iced', baseR: 2.5, dripper: 'Espresso', name: 'Espresso Tonic', meta: 'Spritzy dan cerah',
      about: 'Shot light roast dituang pelan ke tonic dan es. Segar, berkarbonasi, dengan sedikit pahit tonic.',
      flavor: ['spritzy', 'sitrus', 'segar'], best: 'Light roast sitrus, floral, atau tropical seperti Ethiopia natural.',
      why: ['Tonic dingin dan berkarbonasi menonjolkan asam buah, jadi jangan pakai medium roast gelap.', 'Shot dituang pelan di sendok supaya berlapis dan karbonasi tidak pecah.', 'Rasio 1:2,5 menjaga shot tidak terlalu pekat melawan tonic.'],
      build: function (c) {
        return espBuild(c, { tagline: 'Shot light roast di atas tonic dan es.', pre: 6, time: 30, tmin: 27, tmax: 33, tM: 93, tL: 94,
          specs: function (y) { return [sp('Tonic', g(c.d * 7), 'g'), sp('Es', g(c.d * 5), 'g')]; },
          prepExtra: ['Isi gelas dengan es dan tonic dingin, tinggalkan ruang untuk shot.'],
          finalNote: 'Tuang shot pelan di atas punggung sendok ke tonic. Jangan diaduk keras.' });
      } },
    { id: 'espIcedLatte', kind: 'espresso', group: 'iced', baseR: 2, dripper: 'Espresso', name: 'Iced Latte (Espresso)', meta: 'Kopi susu dingin',
      about: 'Shot double di atas susu dingin dan es. Kopinya tetap terasa, dan es sudah ada di gelas.',
      flavor: ['creamy', 'karamel', 'manis'], best: 'Medium roast cokelat atau karamel.',
      why: ['Shot panas ke es langsung dingin, jadi rasa kopi tetap pekat.', 'Susu dingin di gelas meredam asam dan menambah manis.', 'Rasio 1:2 menjaga rasa kopi di tengah susu dan es.'],
      build: function (c) {
        return espBuild(c, { tagline: 'Shot double ke susu dingin dan es.', pre: 6, time: 29, tmin: 26, tmax: 32, tM: 93, tL: 94,
          specs: function (y) { return [sp('Susu dingin', g(y * 5), 'ml'), sp('Es', g(c.d * 5), 'g')]; },
          prepExtra: ['Isi gelas dengan es dan susu dingin sebelum shot.'],
          finalNote: 'Tuang shot ke susu dan es, aduk pelan.' });
      } },
    { id: 'espTurbo', kind: 'espresso', group: 'hot', exp: true, baseR: 3, dripper: 'Espresso', name: 'Turbo Shot', meta: 'Kasar, cepat, 1:3',
      about: 'Eksperimen: grind jauh lebih kasar, rasio 1:3, dan shot hanya sekitar 15 detik. Idealnya di mesin yang bisa menurunkan tekanan ke sekitar 6 bar.',
      hypo: 'Grind kasar dan aliran cepat pada 1:3 bisa menghasilkan ekstraksi setara shot klasik, tapi lebih jernih dan lebih toleran terhadap puck prep.',
      watch: ['Bandingkan dengan Espresso Modern 1:2,5 dengan beans yang sama.', 'Cek apakah shot lebih jernih dan manis, atau malah terlalu ringan. Di mesin 9 bar tetap bisa dicoba, tapi hasilnya bisa beda.'], compare: 'espModern',
      build: function (c) {
        return espBuild(c, { tagline: 'Grind kasar, 1:3 dalam sekitar 15 detik.', pre: 2, time: 16, tmin: 14, tmax: 18, tM: 92, tL: 93,
          prepExtra: ['Giling jauh lebih kasar dari biasanya, dan kalau mesin lo bisa, turunkan tekanan ke sekitar 6 bar.'],
          extraDial: function (c2, y) { return [['Shot < 12 detik dan asam', 'Halusin 2 klik, atau tambah dosis 0,5 g.'], ['Shot > 20 detik dan pahit', 'Kasarin 2 klik. Turbo harus tetap cepat.']]; } });
      } },
    { id: 'espLongPre', kind: 'espresso', group: 'hot', exp: true, baseR: 2.5, dripper: 'Espresso', name: 'Long Pre-infusion', meta: 'Basah dulu, tekan kemudian',
      about: 'Eksperimen: pre-infusion panjang (sekitar 10 detik) pada tekanan rendah sebelum tekanan penuh. Butuh mesin yang bisa mengatur pre-infusion, atau tahan manual.',
      hypo: 'Puck yang basah merata sebelum tekanan penuh mengurangi channeling, jadi shot lebih manis, rata, dan body naik.',
      watch: ['Bandingkan dengan Espresso Modern 1:2,5 dengan beans yang sama.', 'Waktu total biasanya memanjang 6 sampai 8 detik. Cek apakah shot lebih manis dan lebih rata.'], compare: 'espModern',
      build: function (c) {
        return espBuild(c, { tagline: 'Pre-infusion 12 detik, lalu tekanan penuh.', pre: 12, time: 38, tmin: 34, tmax: 42, tM: 93, tL: 94,
          preNote: 'Nyalakan pompa di tekanan rendah (sekitar 3 bar). Biarkan puck basah merata, tetes pertama muncul menjelang detik ke-12.',
          prepExtra: ['Kalau mesin lo tidak punya kontrol pre-infusion, nyalakan pompa singkat lalu tahan beberapa detik, kalau mesin memungkinkan.'] });
      } },
    { id: 'espLowTemp', kind: 'espresso', group: 'hot', exp: true, baseR: 2.5, dripper: 'Espresso', name: 'Low-Temp Light', meta: '90°C untuk natural cerah',
      about: 'Eksperimen: shot light roast di sekitar 90°C, bukan 94 sampai 95°C. Butuh mesin dengan kontrol suhu.',
      hypo: 'Natural Ethiopia yang terasa terlalu tajam bisa lebih lembut di suhu lebih rendah. Manis halus naik, tapi risiko under-extracted juga naik.',
      watch: ['Bandingkan dengan Espresso Modern pada 94°C, dengan beans yang sama.', 'Cek apakah asam tajam melunak atau shot malah jadi tipis. Kalau tipis, naikkan suhu 2°C.'], compare: 'espModern',
      build: function (c) {
        return espBuild(c, { tagline: 'Light roast 1:2,5 di 90°C.', pre: 6, time: 30, tmin: 27, tmax: 33, tM: 90, tL: 90 });
      } }
  ];

  /* ---------- builder espresso ---------- */
  function espBuild(c, o) {
    var y = g(c.d * c.ratio), pre = o.pre, time = o.time, temp = c.light ? o.tL : o.tM;
    var steps = finalize([
      wait(0, 'Pre-infusion', o.preNote || 'Nyalakan pompa dan mulai timer. Tetes pertama muncul sekitar detik ke-' + pre + '.'),
      pour(pre, y, null, 'Ekstraksi', 'Aliran seperti madu hangat, stabil. Kalau menyembur atau miring, itu channeling.', time - pre),
      act(time, null, 'Stop shot', 'Matikan pompa di ' + y + ' g. Angka biasanya naik 1 sampai 2 g setelah stop, jadi stop sedikit lebih awal. ' + (o.finalNote || 'Cek waktu dan rasa.'))
    ]);
    var specs = [sp('Dosis', c.d, 'g'), sp('Hasil', y, 'g'), sp('Rasio', fmtR(c.ratio)), sp('Waktu', o.tmin + ' – ' + o.tmax, 'dtk'), sp('Suhu', temp, '°C'), sp('Pre-infusion', pre, 'dtk')];
    if (o.specs) { specs = specs.concat(o.specs(y)); }
    var prep = ['Bilas group head, lalu panaskan portafilter dan cangkir.', 'Timbang ' + c.d + ' g kopi. Semprot beans 1 kali air (RDT) kalau grinder lo statis.', 'Distribusi dengan WDT, ratakan, tamp lurus, bersihkan bibir basket.', 'Taruh gelas di timbangan dan nolkan. Target hasil ' + y + ' g.'];
    if (o.prepExtra) { prep = prep.concat(o.prepExtra); }
    var dial = [
      ['Shot < ' + (o.tmin - 3) + ' dtk, asam, tipis', 'Halusin 1 sampai 2 klik di R3, atau tambah dosis 0,5 g.'],
      ['Shot > ' + (o.tmax + 5) + ' dtk, pahit, kering', 'Kasarin 1 sampai 2 klik, atau kurangi dosis 0,5 g.'],
      ['Waktu pas tapi asam', 'Perbesar hasil: ' + y + ' g jadi ' + (y + 5) + ' g, atau naikkan suhu 1 sampai 2°C.'],
      ['Waktu pas tapi pahit', 'Hentikan lebih awal di ' + Math.max(1, y - 4) + ' g, atau turunkan suhu 1 sampai 2°C.'],
      ['Aliran menyembur atau tidak rata', 'Channeling. Perbaiki puck prep: WDT, tamp lurus, jangan overfill basket.']
    ];
    if (o.extraDial) { dial = dial.concat(o.extraDial(c, y)); }
    return { tagline: o.tagline, temp: temp, hot: y, finish: time, finishText: o.tmin + ' – ' + o.tmax + ' dtk', bands: [], steps: steps, specs: specs, prep: prep, extraDial: dial };
  }

  /* Profil rasa: skala 1 sampai 5 adalah perkiraan relatif antar resep di halaman ini, bukan hasil pengukuran. */
  var PROFILES = {
    classic: { purpose: 'Resep acuan. Pakai ini buat kenalan sama beans baru dan buat pembanding eksperimen.',
      body: [3, 'Sedang. Filter kertas menahan minyak, dan tiga tuangan memberi kontak air yang wajar.'],
      acid: [3, 'Sedang dan bersih. Suhu 92 sampai 94°C mengeluarkan asam buah tanpa membuatnya tajam.'],
      sweet: [3, 'Cukup manis. Ekstraksi tengah-tengah, gula dari beans keluar sebelum pahit mulai muncul.'],
      clear: [4, 'Tinggi. Aliran lewat bed pelan dan rata, partikel halus tertahan filter.'] },
    hoffmann: { purpose: 'Hasil bersih dan manis dengan usaha minimal. Cocok buat harian dan light roast.',
      body: [3, 'Sedang. Aduk dan swirl meratakan bed, jadi ekstraksi merata dan tidak tipis.'],
      acid: [4, 'Cerah dan terang. Air 96°C di light roast menarik asam buah, tuangan besar menjaganya tetap utuh.'],
      sweet: [4, 'Manis. Bed rata berarti gula terekstrak merata dan jarang ada bagian yang kurang ekstrak.'],
      clear: [4, 'Tinggi. Bed datar di akhir artinya drawdown rata dan jarang channeling.'] },
    fourSix: { purpose: 'Buat ngatur rasa tanpa ganti grind: geser pour 1 dan 2 buat manis versus asam, pecah 60% buat kuat versus ringan.',
      body: [3, 'Sedang. Grind kasar dan pecahan tuangan memberi body ringan sampai sedang, bisa dinaikkan lewat pecahan 60%.'],
      acid: [3, 'Bisa diatur. Pour 1 lebih besar, asam lebih cerah. Pour 1 lebih kecil, asam lebih lembut.'],
      sweet: [4, 'Manis. Jeda 45 detik memberi waktu rendam singkat tiap tuangan, dan pour 1 kecil mendorong manis.'],
      clear: [4, 'Tinggi. Grind kasar dan agitasi rendah membuat cup jernih.'] },
    wbrc: { purpose: 'Mencoba pola juara dunia 2024: tuangan awal kecil, makin besar, untuk beans spesial.',
      body: [3, 'Sedang. Rasio 1:15,9 dan empat tuangan cepat memberi body sedang tanpa berat.'],
      acid: [4, 'Cerah dan kompleks. Suhu 93°C dan tuangan cepat menarik asam buah dan floral dari light roast.'],
      sweet: [4, 'Manis dan bulat. Tuangan terakhir paling besar, air terakhir melewati bed yang sudah rata.'],
      clear: [5, 'Sangat jernih. Aslinya resep ini dibuat buat kejernihan tinggi, di V60 hasilnya sedikit lebih berisi.'] },
    rao: { purpose: 'Teknik paling sederhana dan mudah diulang: satu tuangan stabil, sedikit variabel yang harus lo kontrol.',
      body: [4, 'Cukup tebal. Satu tuangan panjang menjaga bed terendam dan kontak air lebih lama.'],
      acid: [3, 'Sedang. Suhu 94 sampai 96°C menarik asam tapi menyeimbangkannya dengan manis.'],
      sweet: [4, 'Manis. Agitasi stabil dan Rao spin meratakan bed, ekstraksi lebih lengkap.'],
      clear: [3, 'Sedang. Aliran terus-menerus lebih banyak menggerakkan bubuk dibanding tuangan terpisah.'] },
    japanese: { purpose: 'Kopi dingin yang cerah dan aromatik, pas buat iklim panas. Es jadi bagian dari rasio.',
      body: [2, 'Ringan. Sebagian air diganti es sehingga seduhnya lebih pekat lalu diencerkan, hasil akhirnya ringan.'],
      acid: [5, 'Paling cerah. Pendinginan langsung menahan asam buah dan aroma volatil yang biasanya hilang waktu kopi pelan mendingin.'],
      sweet: [3, 'Manis segar. Dingin menurunkan persepsi manis, jadi manisnya bersih tapi tidak pekat.'],
      clear: [5, 'Sangat jernih. Seduh V60 biasa, partikel halus tertahan filter, es tidak menambah keruh.'] },
    switchIced: { purpose: 'Buat light roast yang terasa tipis di V60 biasa: rendam dulu supaya manis dan body naik, lalu drip supaya tetap jernih.',
      body: [4, 'Lebih tebal dari Japanese. Fase rendam (immersion) mengeluarkan lebih banyak senyawa penyusun body.'],
      acid: [4, 'Cerah tapi lebih bulat. Rendam melembutkan tepi asam dibanding percolation murni.'],
      sweet: [5, 'Paling manis di grup dingin. Rendam memberi waktu kontak panjang sehingga gula terekstrak penuh.'],
      clear: [4, 'Cukup jernih. Setelah dibuka, kopi lewat filter sehingga sebagian besar partikel tertahan.'] },
    latte: { purpose: 'Kopi susu dingin yang rasa kopinya tidak hilang. Konsentrat 1:8 sengaja dibuat pekat buat menahan susu.',
      body: [5, 'Paling tebal. Konsentrat pekat ditambah susu menambah rasa penuh dan creamy.'],
      acid: [2, 'Rendah. Susu menetralkan asam, dan suhu lebih rendah menekan keasaman.'],
      sweet: [4, 'Manis. Laktosa susu menambah manis, ditambah karamel dari medium roast.'],
      clear: [2, 'Rendah. Susu membuat cup buram, dan di resep ini kejernihan bukan tujuan.'] },
    tonic: { purpose: 'Minuman segar dan berkarbonasi buat cuaca panas, memanfaatkan asam buah dari light roast.',
      body: [2, 'Ringan. Tonic encer, dan konsentrat hanya sebagian kecil dari total cairan.'],
      acid: [5, 'Cerah dan spritzy. Asam kopi bertemu rasa sitrus tonic dan karbonasi.'],
      sweet: [3, 'Sedang. Gula dalam tonic memberi manis, dan konsentrat memberi manis buah.'],
      clear: [4, 'Jernih di seduhan, tapi tonic menambah rasa pahit dari kuinin yang bisa menutupi kopi kalau beans kurang cerah.'] },
    tempStep: { purpose: 'Menguji apakah air lebih dingin di akhir menekan pahit tanpa mengurangi manis.',
      body: [3, 'Perkiraan: sama seperti Classic. Perubahannya di suhu, bukan di kontak air.'],
      acid: [3, 'Perkiraan: mirip Classic. Asam keluar di awal waktu air masih panas.'],
      sweet: [4, 'Perkiraan: sedikit lebih manis. Pahit dan sepat yang keluar belakangan harusnya berkurang.'],
      clear: [4, 'Perkiraan: sama seperti Classic.'] },
    doubleBloom: { purpose: 'Menguji apakah dua tahap bloom menolong beans yang masih segar, dengan bed yang lebih rata.',
      body: [3, 'Perkiraan: sedang, sama seperti Classic, atau sedikit naik karena kontak air lebih lama.'],
      acid: [3, 'Perkiraan: sedikit lebih lembut. Gas keluar penuh sehingga air membasahi bubuk lebih rata.'],
      sweet: [4, 'Perkiraan: lebih manis. Bed rata dan channeling berkurang.'],
      clear: [4, 'Perkiraan: sama atau sedikit lebih jernih dari Classic.'] },
    bypass: { purpose: 'Menguji apakah seduh pekat lalu diencerkan memberi rasa lebih bersih dibanding satu seduhan penuh.',
      body: [2, 'Perkiraan: lebih ringan dari Classic karena sebagian air hanya mengencerkan.'],
      acid: [4, 'Perkiraan: terasa lebih cerah. Asam kurang tertutup pahit akhir.'],
      sweet: [3, 'Perkiraan: manis bersih tapi bisa terasa tipis.'],
      clear: [5, 'Perkiraan: sangat bersih. Air bypass tidak melewati bed sehingga tidak menambah ekstraksi pahit.'] },
    slowSwitch: { purpose: 'Menguji steep panjang dengan grind lebih kasar: body dan manis naik, tapi kejernihan turun.',
      body: [5, 'Perkiraan: tebal. Rendam 4 menit mengeluarkan banyak senyawa body.'],
      acid: [3, 'Perkiraan: lebih lembut dari Switch Hybrid biasa. Asam tertutup manis dan body.'],
      sweet: [5, 'Perkiraan: sangat manis, selama steep tidak berlebihan sampai pahit.'],
      clear: [3, 'Perkiraan: lebih rendah. Steep lama membawa lebih banyak partikel halus.'] },
    highPour: { purpose: 'Menguji apakah tuang tinggi (agitasi lebih kuat) menaikkan manis di light roast tanpa menghaluskan grind.',
      body: [3, 'Perkiraan: sedikit naik karena agitasi lebih kuat.'],
      acid: [4, 'Perkiraan: cerah seperti Japanese, bisa agak tajam kalau terlalu banyak agitasi.'],
      sweet: [4, 'Perkiraan: lebih manis kalau Japanese biasa terasa kurang ekstrak.'],
      clear: [4, 'Perkiraan: sedikit turun dari Japanese karena bubuk lebih banyak teraduk.'] },

    espClassic: { purpose: 'Patokan espresso: titik awal dial-in untuk medium roast dan basis minuman susu.',
      body: [4, 'Tebal. Tekanan 9 bar mengeluarkan minyak dan koloid yang membentuk body.'],
      acid: [3, 'Sedang. Di 1:2 asam masih ada tapi dibulatkan oleh manis.'],
      sweet: [3, 'Cukup manis. Ekstraksi di tengah, gula keluar sebelum pahit akhir muncul.'],
      clear: [2, 'Rendah. Espresso tidak disaring kertas, jadi partikel dan minyak membuat cup lebih berat.'] },
    espModern: { purpose: 'Light roast espresso yang manis dan cerah tanpa asam menusuk.',
      body: [3, 'Sedang. Rasio panjang membuat shot lebih ringan dari klasik.'],
      acid: [5, 'Cerah. Light roast menyimpan asam buah, dan suhu tinggi membuatnya lebih bulat.'],
      sweet: [4, 'Manis. Air lebih banyak menarik gula yang sulit larut pada beans padat.'],
      clear: [3, 'Sedang. Lebih jernih dari 1:2, tapi tetap lebih berat dari filter.'] },
    espRistretto: { purpose: 'Shot pendek, intens, dan manis, buat yang suka kental atau buat susu.',
      body: [5, 'Paling tebal. Air sedikit memekatkan cairan dan koloid.'],
      acid: [3, 'Sedang di medium roast. Di light roast bisa tajam karena ekstraksi pendek.'],
      sweet: [4, 'Manis pekat. Gula keluar awal, dan pahit akhir belum ikut.'],
      clear: [1, 'Sangat rendah. Pekat dan berat, kejernihan bukan tujuan.'] },
    espMilk: { purpose: 'Shot untuk flat white dan latte: cukup pekat supaya tidak hilang di susu.',
      body: [4, 'Tebal. Shot pekat ditambah susu menambah rasa penuh.'],
      acid: [2, 'Rendah. Susu menetralkan asam.'],
      sweet: [4, 'Manis. Karamel medium roast bertemu laktosa susu.'],
      clear: [2, 'Rendah. Susu membuat cup buram.'] },
    espIcedAmericano: { purpose: 'Kopi dingin ringan dengan rasa espresso untuk cuaca panas.',
      body: [3, 'Sedang. Shot memberi body, air dan es mengencerkannya.'],
      acid: [3, 'Sedang. Dingin menonjolkan asam, air menurunkan intensitasnya.'],
      sweet: [3, 'Sedang. Dingin menurunkan persepsi manis.'],
      clear: [4, 'Cukup jernih. Pengenceran membuat rasa lebih bersih dari shot langsung.'] },
    espTonic: { purpose: 'Minuman segar berkarbonasi dari light roast buah.',
      body: [2, 'Ringan. Tonic encer dan karbonasi menipiskan rasa.'],
      acid: [5, 'Cerah dan spritzy. Asam kopi bertemu sitrus tonic dan karbonasi.'],
      sweet: [3, 'Sedang. Gula tonic memberi manis, bukan dari kopi.'],
      clear: [3, 'Sedang. Tonic menambah pahit kuinin yang bisa menutupi nuansa halus.'] },
    espIcedLatte: { purpose: 'Es kopi susu yang rasa kopinya tetap terasa.',
      body: [4, 'Tebal. Shot pekat dan susu dingin menjaga rasa penuh.'],
      acid: [2, 'Rendah. Susu meredam asam.'],
      sweet: [4, 'Manis. Karamel medium roast bertemu manis susu.'],
      clear: [2, 'Rendah. Susu membuat cup buram.'] },
    espTurbo: { purpose: 'Menguji apakah grind kasar, 1:3, dan shot cepat memberi cup lebih jernih dengan ekstraksi setara.',
      body: [2, 'Perkiraan: ringan. Rasio 1:3 dan aliran cepat membuat cup lebih encer.'],
      acid: [4, 'Perkiraan: cerah.'],
      sweet: [4, 'Perkiraan: manis bersih kalau tidak under-extracted.'],
      clear: [5, 'Perkiraan: sangat jernih, mendekati filter.'] },
    espLongPre: { purpose: 'Menguji apakah pre-infusion panjang membuat puck basah merata dan shot lebih manis.',
      body: [4, 'Perkiraan: lebih tebal dari Modern karena puck basah merata.'],
      acid: [4, 'Perkiraan: cerah tapi lebih bulat.'],
      sweet: [4, 'Perkiraan: lebih manis dan rata.'],
      clear: [3, 'Perkiraan: sedang, mirip Modern.'] },
    espLowTemp: { purpose: 'Menguji apakah suhu 90°C melunakkan asam tajam pada natural cerah.',
      body: [3, 'Perkiraan: sedang, mirip Modern.'],
      acid: [3, 'Perkiraan: asam tajam melunak, tapi bisa terasa tipis.'],
      sweet: [3, 'Perkiraan: manis halus, dengan risiko under-extracted.'],
      clear: [4, 'Perkiraan: cukup jernih.'] }
  };

  var BASE_R = { classic: 16, hoffmann: 16.67, fourSix: 15, wbrc: 15.9, rao: 16.5, japanese: 16, switchIced: 16.7, latte: 8, tonic: 8, tempStep: 16, doubleBloom: 16, bypass: 16.5, slowSwitch: 16.7, highPour: 16 };
  (function () {
    for (var i = 0; i < RECIPES.length; i++) {
      var r = RECIPES[i];
      if (BASE_R.hasOwnProperty(r.id)) { r.baseR = BASE_R[r.id]; }
      if (r.id === 'latte' || r.id === 'tonic') { r.fixedRatio = true; }
    }
  })();

  function findRecipe(id) { for (var i = 0; i < RECIPES.length; i++) { if (RECIPES[i].id === id) { return RECIPES[i]; } } return null; }

  function buildModel(id, d, roast, strength, ratio) {
    var rec = findRecipe(id);
    var c = { d: d, roast: roast, light: roast === 'light', shift: SHIFT[strength] };
    if (rec.kind === 'espresso') { c.ratio = (ratio !== undefined && ratio !== null) ? ratio : rec.baseR; c.shift = 0; }
    else if (ratio !== undefined && ratio !== null && !rec.fixedRatio) { c.shift = ratio - rec.baseR; }
    var m = rec.build(c);
    m.id = rec.id; m.name = rec.name; m.group = rec.group; m.dripper = rec.dripper; m.exp = !!rec.exp; m.mode = rec.kind === 'espresso' ? 'espresso' : 'filter';
    m.about = rec.about; m.flavor = rec.flavor || []; m.best = rec.best || ''; m.why = rec.why || [];
    m.profile = PROFILES[rec.id]; m.hypo = rec.hypo || ''; m.watch = rec.watch || []; m.compare = rec.compare || '';
    m.clicks = BASE_CLICKS[rec.id] + (c.light ? (rec.kind === 'espresso' ? LIGHT_SHIFT_E : LIGHT_SHIFT) : 0);
    m.dialin = (rec.kind === 'espresso' ? [] : dialGeneric()).concat(m.extraDial || []);
    return m;
  }

  var RATIO_V60 = [
    { r: 13, name: 'Pekat sekali', d: 'Body berat dan syrupy, manis pekat. Dipakai untuk seduh yang akan diencerkan (bypass) atau ditahan es. Sendirian bisa terasa berat dan sulit rata.', use: 'Bypass V60' },
    { r: 14, name: 'Kuat', d: 'Manis pekat dan berstruktur, tapi mudah terasa berat. Cocok buat yang suka cup tebal, atau seduh yang akan kena es.', use: 'Switch Hybrid versi kuat' },
    { r: 15, name: 'Kuat tapi seimbang', d: 'Rasio 4:6 Kasuya. Manis dan berstruktur, asam tetap jelas.', use: '4:6' },
    { r: 16, name: 'Standar seimbang', d: 'Titik awal paling aman untuk beans baru. Body sedang, manis dan asam sama-sama terasa.', use: 'Classic, Japanese Iced' },
    { r: 16.67, name: 'Cerah dan bersih', d: 'Rasio Hoffmann Ultimate. Sedikit lebih ringan dari 1:16, asam lebih terang dan aroma lebih jelas.', use: 'Hoffmann, Switch Hybrid' },
    { r: 17, name: 'Ringan, seperti teh', d: 'Floral dan aroma menonjol, body tipis. Cocok untuk light roast yang kompleks. Kalau grind terlalu kasar, mudah terasa tipis.', use: 'Light roast floral' },
    { r: 18, name: 'Sangat ringan', d: 'Jernih dan halus, tapi mudah terasa tipis atau asam kalau ekstraksi kurang. Untuk beans yang gampang terekstrak.', use: '' }
  ];
  var RATIO_ESP = [
    { r: 1, name: 'Ristretto ekstrem', d: 'Sangat pekat dan kental. Manis tebal, tapi risiko asam tajam, terutama pada light roast.', use: '' },
    { r: 1.5, name: 'Ristretto', d: 'Pekat dan manis, pahit akhir tidak ikut. Waktu sekitar 20 sampai 25 detik.', use: 'Ristretto' },
    { r: 2, name: 'Klasik', d: 'Seimbang. Waktu sekitar 25 sampai 30 detik. Titik awal untuk medium roast.', use: 'Espresso Klasik, minuman susu' },
    { r: 2.5, name: 'Modern, light roast', d: 'Lebih manis dan jernih pada light roast. Waktu sekitar 28 sampai 36 detik.', use: 'Espresso Modern, Espresso Tonic' },
    { r: 3, name: 'Long atau turbo', d: 'Jernih dan ringan, mendekati filter. Risiko tipis kalau ekstraksi kurang. Waktu bergantung grind, dari turbo (15 detik) sampai shot panjang.', use: 'Turbo Shot' }
  ];

  var KNOBS = {
    v60: [
      { k: 'Grind', a: ['Lebih halus', 'Ekstraksi naik, drawdown lebih lama, manis keluar. Terlalu halus: pahit, sepat, atau mampet.'], b: ['Lebih kasar', 'Ekstraksi turun, drawdown cepat. Terlalu kasar: asam tajam dan tipis.'], tip: 'Ini tuas terbesar. Di R3 geser 2 sampai 3 klik per percobaan.' },
      { k: 'Suhu air', a: ['Lebih panas', 'Ekstraksi naik, aroma dan manis terbuka. Terlalu panas di medium roast: pahit.'], b: ['Lebih dingin', 'Ekstraksi turun, rasa lebih lembut dan bisa flat. Cocok untuk roast yang lebih gelap.'], tip: 'Light roast padat mulai 94 sampai 96°C. Medium 90 sampai 93°C.' },
      { k: 'Agitasi (tuang tinggi, aduk, swirl)', a: ['Lebih banyak', 'Ekstraksi naik dan lebih rata kalau terkontrol. Berlebihan: fines terangkat, pahit, mampet.'], b: ['Lebih sedikit', 'Bed lebih tenang dan cup lebih jernih, tapi bisa kurang ekstrak.'], tip: 'Tuang rendah dan stabil dulu. Tambah agitasi hanya kalau light roast terasa asam.' },
      { k: 'Waktu kontak', a: ['Lebih lama (steep, jeda)', 'Ekstraksi naik dan body naik. Terlalu lama: pahit.'], b: ['Lebih singkat', 'Ekstraksi turun dan lebih jernih. Terlalu singkat: asam.'], tip: 'Di Switch atur lewat lama steep sebelum dibuka, 15 detik per langkah.' },
      { k: 'Rasio (air per gram kopi)', a: ['Air lebih banyak (1:17, 1:18)', 'Kekuatan turun, cup lebih ringan. Ekstraksi cenderung naik sedikit.'], b: ['Air lebih sedikit (1:14, 1:15)', 'Kekuatan naik, body dan manis pekat. Ekstraksi cenderung turun sedikit.'], tip: 'Pakai rasio untuk mengatur kekuatan, bukan untuk memperbaiki rasa asam atau pahit.' },
      { k: 'Dosis (rasio tetap)', a: ['Lebih banyak kopi', 'Bed lebih tebal, drawdown lebih lama. Di V60 terlalu banyak bisa mampet.'], b: ['Lebih sedikit kopi', 'Bed tipis, drawdown cepat. Di bawah 12 g mudah channeling.'], tip: 'Atur dosis lewat selektor di atas, semua angka resep ikut menyesuaikan.' }
    ],
    esp: [
      { k: 'Grind', a: ['Lebih halus', 'Shot lebih lambat, ekstraksi naik. Terlalu halus: pahit, kering, atau puck tersumbat.'], b: ['Lebih kasar', 'Shot lebih cepat, ekstraksi turun. Terlalu kasar: asam tajam dan tipis.'], tip: 'Satu klik R3 cukup besar untuk espresso. Pakai satu atau dua klik, dan coba dosis atau hasil dulu untuk fine-tune.' },
      { k: 'Dosis', a: ['Lebih banyak', 'Puck lebih padat, shot lebih lambat, body naik. Overfill menyentuh shower screen.'], b: ['Lebih sedikit', 'Shot lebih cepat dan mudah channeling.'], tip: 'Plus minus 0,5 g adalah cara fine-tune yang halus tanpa menyentuh grinder.' },
      { k: 'Hasil (rasio)', a: ['Hasil lebih banyak (1:2,5, 1:3)', 'Ekstraksi naik, cup lebih ringan dan jernih. Terlalu banyak: pahit atau hampa.'], b: ['Hasil lebih sedikit (1:1,5, 1:2)', 'Lebih pekat dan manis tebal. Terlalu sedikit: asam.'], tip: 'Light roast biasanya lebih cocok di 1:2,5 sampai 1:3. Medium roast 1:2.' },
      { k: 'Suhu', a: ['Lebih panas', 'Ekstraksi naik, asam lebih bulat. Terlalu panas: pahit.'], b: ['Lebih dingin', 'Ekstraksi turun. Cocok untuk roast gelap, tapi light roast bisa jadi asam atau tipis.'], tip: 'Light roast 94 sampai 95°C. Medium 92 sampai 93°C.' },
      { k: 'Pre-infusion dan tekanan', a: ['Pre-infusion lebih panjang', 'Puck basah merata, channeling berkurang, shot lebih manis. Waktu total memanjang.'], b: ['Tanpa atau pendek', 'Aliran lebih cepat, lebih jernih di grind kasar (turbo), tapi lebih rentan channeling.'], tip: 'Kalau mesin lo tidak bisa mengatur, abaikan dulu. Fokus ke grind, dosis, dan hasil.' }
    ]
  };

  var DIAG = {
    v60: [
      { id: 'sour', label: 'Asam tajam dan tipis', diag: 'Under-extracted. Air baru membawa asam dan belum sempat menarik gula.',
        causes: ['Grind terlalu kasar (drawdown di bawah sekitar 2:30).', 'Air kurang panas atau cepat dingin.', 'Agitasi terlalu sedikit atau waktu total terlalu pendek.', 'Light roast padat butuh ekstraksi lebih kuat.'],
        fixes: ['Halusin 2 sampai 3 klik di R3.', 'Naikkan suhu 1 sampai 2°C (light roast sampai 96°C).', 'Tambah agitasi: swirl, tuang lebih tinggi, atau aduk pelan.', 'Di Switch, perpanjang steep 15 detik.'] },
      { id: 'bitter', label: 'Pahit, kering, sepat', diag: 'Over-extracted. Air menarik senyawa pahit setelah gula habis.',
        causes: ['Grind terlalu halus.', 'Suhu terlalu tinggi untuk medium roast.', 'Waktu terlalu lama atau agitasi berlebihan.', 'Terlalu banyak fines di bed.'],
        fixes: ['Kasarin 2 sampai 3 klik di R3.', 'Turunkan suhu 2°C.', 'Kurangi aduk dan tuang lebih rendah.', 'Di Switch, pendekkan steep 15 detik.'] },
      { id: 'thin', label: 'Tipis seperti teh, tapi tidak asam', diag: 'Kekuatan terlalu rendah, bukan masalah ekstraksi.',
        causes: ['Rasio terlalu banyak air.', 'Dosis terlalu kecil untuk volume seduhan.'],
        fixes: ['Rapatkan rasio, misalnya 1:16 jadi 1:15, lewat kontrol Rasio.', 'Naikkan dosis 1 sampai 2 g.', 'Jangan halusin grind dulu, ekstraksinya mungkin sudah pas.'] },
      { id: 'strong', label: 'Terlalu pekat dan berat', diag: 'Kekuatan terlalu tinggi, kadang disertai over-extraction.',
        causes: ['Rasio terlalu rapat.', 'Grind terlalu halus sehingga ekstraksi berlebih.'],
        fixes: ['Renggangkan rasio, misalnya 1:17.', 'Kalau ada pahit juga, kasarin 1 sampai 2 klik.', 'Turunkan agitasi.'] },
      { id: 'sourbitter', label: 'Asam dan pahit sekaligus', diag: 'Ekstraksi tidak merata, biasanya channeling atau campuran fines dan bubuk kasar.',
        causes: ['Bed tidak rata atau miring.', 'Static membuat bubuk menempel dan menggumpal.', 'Tuangan terlalu deras sehingga membuat jalur air.'],
        fixes: ['Ratakan bed dan swirl setelah bloom.', 'Semprot beans 1 sampai 2 kali air sebelum giling (RDT).', 'Tuang lebih lembut dan stabil.', 'Jangan ubah grind dulu, perbaiki teknik tuang.'] },
      { id: 'fast', label: 'Drawdown terlalu cepat', diag: 'Air lewat terlalu cepat, hampir pasti under-extracted.',
        causes: ['Grind terlalu kasar.', 'Dosis terlalu sedikit untuk bed.', 'Bed bolong atau tidak rata.'],
        fixes: ['Halusin 3 klik.', 'Ratakan bed sebelum tuang.', 'Naikkan dosis 1 sampai 2 g.'] },
      { id: 'slow', label: 'Drawdown lama atau mampet', diag: 'Fines menyumbat filter dan memperlambat aliran.',
        causes: ['Grind terlalu halus.', 'Terlalu banyak agitasi mengangkat fines.', 'Dosis terlalu banyak untuk V60.'],
        fixes: ['Kasarin 3 klik.', 'Tuang lebih lembut dan jangan terlalu banyak aduk.', 'Bilas filter dengan baik, dan kurangi dosis kalau perlu.'] },
      { id: 'flat', label: 'Flat, hampa, aroma kurang', diag: 'Biasanya masalah bahan atau air, bukan grind.',
        causes: ['Beans terlalu lama (lewat beberapa minggu), atau terlalu baru dan masih penuh gas.', 'Air sangat lunak (RO murni) atau terlalu keras.', 'Suhu terlalu rendah.'],
        fixes: ['Cek tanggal roast. Beans baru biasanya enak 7 sampai 14 hari setelah roast.', 'Pakai air dengan mineral moderat, bukan RO murni.', 'Naikkan suhu 1 sampai 2°C.'] },
      { id: 'inconsistent', label: 'Hasil naik turun tiap brew', diag: 'Ada variabel yang belum terkontrol.',
        causes: ['Air atau waktu tuang diperkirakan, bukan ditimbang.', 'Pola tuang berubah-ubah.', 'Beberapa variabel diubah sekaligus.'],
        fixes: ['Timbang semua, dan pakai timer.', 'Pakai resep yang sama beberapa kali sebelum mengubah.', 'Catat klik, suhu, dan waktu di kolom Catatan resep.'] }
    ],
    esp: [
      { id: 'fastsour', label: 'Shot cepat, asam, tipis', diag: 'Under-extracted karena aliran terlalu cepat.',
        causes: ['Grind terlalu kasar.', 'Dosis terlalu sedikit.', 'Puck tidak rata sehingga air lewat jalur mudah.'],
        fixes: ['Halusin 1 sampai 2 klik di R3.', 'Atau tambah dosis 0,5 g.', 'Cek puck prep.'] },
      { id: 'slowbitter', label: 'Shot lambat, pahit, kering', diag: 'Over-extracted atau puck terlalu padat.',
        causes: ['Grind terlalu halus.', 'Dosis terlalu banyak untuk basket.', 'Hasil terlalu banyak.'],
        fixes: ['Kasarin 1 sampai 2 klik.', 'Atau kurangi dosis 0,5 g.', 'Stop shot 3 sampai 5 g lebih awal.'] },
      { id: 'sournormal', label: 'Asam padahal waktu normal', diag: 'Ekstraksi kurang walau waktu pas, biasanya hasil terlalu sedikit untuk light roast.',
        causes: ['Rasio 1:2 terlalu pendek untuk beans padat.', 'Suhu terlalu rendah.', 'Beans terlalu fresh dan masih penuh gas.'],
        fixes: ['Naikkan hasil dari 1:2 ke 1:2,5 (36 jadi 45 g pada 18 g).', 'Naikkan suhu 1 sampai 2°C.', 'Kalau mesin bisa, tambah pre-infusion.'] },
      { id: 'bitternormal', label: 'Pahit padahal waktu normal', diag: 'Ekstraksi berlebih walau waktu pas.',
        causes: ['Hasil terlalu banyak.', 'Suhu terlalu tinggi untuk roast yang lebih gelap.'],
        fixes: ['Stop 3 sampai 5 g lebih awal.', 'Turunkan suhu 1 sampai 2°C.', 'Kasarin 1 klik.'] },
      { id: 'channel', label: 'Menyembur atau menetes tidak rata', diag: 'Channeling. Air menemukan jalur mudah di puck.',
        causes: ['Bubuk menggumpal (static atau clumping).', 'Tamp miring atau tidak rata.', 'Basket overfilled.'],
        fixes: ['WDT dengan jarum untuk memecah gumpalan.', 'Semprot beans 1 kali sebelum giling (RDT).', 'Tamp lurus, bersihkan bibir basket, jangan overfill.', 'Coba pre-infusion lebih panjang.'] },
      { id: 'weak', label: 'Encer dan hambar', diag: 'Terlalu banyak hasil, atau dosis terlalu kecil untuk basket.',
        causes: ['Rasio terlalu panjang.', 'Dosis di bawah kapasitas basket.', 'Beans sudah lama.'],
        fixes: ['Perpendek hasil, misalnya 1:2,5 jadi 1:2.', 'Naikkan dosis ke kapasitas basket.', 'Cek tanggal roast.'] },
      { id: 'fresh', label: 'Shot tidak stabil dan kosong di beans baru', diag: 'Beans masih penuh CO2, jadi puck menahan gas dan aliran tidak stabil.',
        causes: ['Beans belum cukup istirahat setelah roast.'],
        fixes: ['Istirahatkan beans 7 sampai 14 hari. Light roast sering baru enak lebih lama.', 'Coba pre-infusion lebih panjang.'] },
      { id: 'inconsistent', label: 'Waktu shot lompat-lompat', diag: 'Puck prep atau dosis tidak konsisten.',
        causes: ['Dosis tidak ditimbang.', 'Distribusi dan tamp berubah-ubah.', 'Static menggumpalkan bubuk.'],
        fixes: ['Timbang dosis tiap kali.', 'Pakai alur puck prep yang sama.', 'RDT sebelum giling.'] }
    ]
  };

  var HABITS = {
    v60: [
      'Ubah satu hal per brew. Kalau dua hal berubah, lo tidak tahu mana penyebabnya.',
      'Tetapkan rasio dulu sesuai kekuatan yang lo mau, baru atur grind untuk ekstraksi.',
      'Pakai drawdown (sekitar 2:30 sampai 4:00) sebagai sensor, bukan target. Rasa tetap hakim.',
      'Timbang air, jangan diperkirakan. Pakai timer dan catat klik.',
      'Bilas filter, ratakan bed, dan jaga suhu air tetap. Hal kecil ini yang bikin hasil konsisten.',
      'Beans baru butuh 7 sampai 14 hari istirahat. Kalau rasa flat, cek tanggal roast dulu.'
    ],
    esp: [
      'Mulai dari rasio, baru atur grind supaya waktu masuk jendela resep. Rasa tetap hakim.',
      'Ubah satu hal per shot: grind, dosis, hasil, atau suhu.',
      'Satu klik R3 cukup besar, jadi fine-tune lewat dosis plus minus 0,5 g atau hasil plus minus 2 g.',
      'Puck prep sama tiap kali: RDT, WDT, ratakan, tamp lurus, bersihkan bibir basket.',
      'Timbang dosis dan hasil. Stop shot sedikit sebelum target karena angka naik 1 sampai 2 g setelah stop.',
      'Catat dosis, hasil, waktu, klik, dan rasa. Light roast butuh waktu istirahat lebih lama dari medium.'
    ]
  };


  /* ---------- API publik (semua keluaran berupa string JSON) ---------- */
  function listRecipes() {
    var out = [];
    for (var i = 0; i < RECIPES.length; i++) {
      var r = RECIPES[i];
      out.push({ id: r.id, name: r.name, meta: r.meta, group: r.group, kind: r.kind === 'espresso' ? 'espresso' : 'filter', dripper: r.dripper, exp: !!r.exp, fixedRatio: !!r.fixedRatio, baseRatio: r.baseR });
    }
    return out;
  }
  function validate(id, dose, roast, strength, ratio) {
    var rec = findRecipe(id);
    if (!rec) { return 'resep tidak dikenal: ' + id; }
    if (!(dose >= 5 && dose <= 60)) { return 'dosis di luar 5 sampai 60 g'; }
    if (roast !== 'light' && roast !== 'medium') { return 'roast harus light atau medium'; }
    if (!SHIFT.hasOwnProperty(strength)) { return 'kekuatan harus ringan, pas, atau kuat'; }
    return '';
  }
  return {
    version: 1,
    recipes: function () { return JSON.stringify(listRecipes()); },
    build: function (id, dose, roast, strength, ratio) {
      var err = validate(id, dose, roast, strength, ratio);
      if (err) { return JSON.stringify({ error: err }); }
      return JSON.stringify(buildModel(id, dose, roast, strength, (ratio === undefined || ratio === null || ratio <= 0) ? null : ratio));
    },
    content: function () { return JSON.stringify({ tech: TECH, techOrder: TECH_ORDER, ratioV60: RATIO_V60, ratioEsp: RATIO_ESP, knobs: KNOBS, diag: DIAG, habits: HABITS }); }
  };
})();
