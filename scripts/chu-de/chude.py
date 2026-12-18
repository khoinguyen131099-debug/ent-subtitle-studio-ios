"""Gom từ vựng và câu của Taxi 1! và Taxi 2! theo chủ đề -> ENTSubtitleStudio/French/Chude.json.
Chạy: python3 -I scripts/chu-de/chude.py
Chỉ đọc FrenchA1/ và Taxi2/, không sửa hai thư mục đó."""
import json, re, os, unicodedata, collections

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

TOPICS = [
  ("chao-hoi", "Chào hỏi, giới thiệu", "hand.wave.fill",
   ["chào", "tạm biệt", "hẹn gặp", "cảm ơn", "xin lỗi", "tên", "giới thiệu", "quốc tịch", "khỏe", "làm ơn", "thưa ông", "thưa bà", "rất vui", "tuổi", "quen"],
   ["bonjour", "salut", "merci", "pardon", "excusez*", "appelle*", "enchant*", "au revoir", "bientôt", "madame", "monsieur", "nationalit*", "ça va", "s'il vous", "âge", "ans"]),
  ("quoc-gia", "Đất nước, quốc tịch", "globe.europe.africa.fill", [], []),
  ("gia-dinh", "Gia đình, bạn bè", "person.3.fill",
   ["gia đình", "anh trai", "chị gái", "em gái", "em trai", "con trai", "con gái", "ông bà", "ông nội", "bà nội", "cháu", "chồng", "vợ", "bạn", "cô dâu", "chú rể", "cưới", "sinh nhật", "họ hàng", "anh chị em", "em bé", "đứa trẻ", "trẻ em"],
   ["famille", "père", "mère", "frère", "sœur", "fils", "fille", "parent", "mari", "femme", "ami", "copain", "copine", "mariage", "anniversaire", "enfant", "bébé", "cousin", "oncle", "tante", "grand-*"]),
  ("nha-o", "Nhà ở, đồ đạc", "house.fill",
   ["ngôi nhà", "căn nhà", "ở nhà", "căn hộ", "phòng", "bếp", "tầng", "cửa", "giường", "bàn", "ghế", "tủ", "đồ đạc", "thuê", "chủ nhà", "vườn", "ban công", "nhà tắm", "đèn", "sofa", "tường", "cầu thang", "thang máy", "chìa khóa"],
   ["maison", "appartement", "chambre", "cuisine", "salon", "étage", "porte", "lit", "table", "chaise", "armoire", "meuble", "loyer", "louer", "jardin", "balcon", "salle de bain", "lampe", "canapé", "escalier", "ascenseur", "clé", "immeuble", "pièce"]),
  ("thanh-pho", "Thành phố, chỉ đường", "map.fill",
   ["phố", "đường", "bên phải", "bên trái", "thẳng", "rẽ", "ngã tư", "quảng trường", "cầu", "bản đồ", "khu phố", "bảo tàng", "nhà thờ", "bưu điện", "ngân hàng", "bệnh viện", "công viên", "trường", "gần", "xa", "phía", "góc", "đối diện", "bên cạnh", "giữa", "trước", "sau", "thành phố", "làng", "đại lộ", "địa chỉ"],
   ["rue", "droite", "gauche", "tout droit", "tourner", "carrefour", "place", "pont", "plan", "quartier", "musée", "église", "poste", "banque", "hôpital", "parc", "école", "près", "loin", "à côté", "en face", "entre", "devant", "derrière", "ville", "village", "avenue", "boulevard", "adresse", "nord", "sud", "est", "ouest"]),
  ("di-lai", "Giao thông, du lịch", "airplane",
   ["xe", "tàu", "máy bay", "sân bay", "ga", "vé", "chuyến", "du lịch", "khách sạn", "hành lý", "va li", "đặt phòng", "nghỉ", "kỳ nghỉ", "biển", "đảo", "núi", "khởi hành", "đến nơi", "hộ chiếu", "lái", "đi bộ", "metro", "tàu điện", "xe buýt", "đường ray", "sân ga"],
   ["voiture", "train", "avion", "aéroport", "gare", "billet", "voyage", "hôtel", "bagage", "valise", "réserv*", "vacances", "mer", "île", "montagne", "partir", "arriver", "passeport", "conduire*", "à pied", "métro", "bus", "vélo", "moto", "quai", "voie", "taxi", "aller simple", "aller-retour"]),
  ("mua-sam", "Mua sắm, tiền bạc", "bag.fill",
   ["mua", "bán", "giá", "tiền", "euro", "đắt", "rẻ", "cửa hàng", "chợ", "siêu thị", "thanh toán", "thẻ", "tiền mặt", "trả", "bao nhiêu", "cỡ", "khách hàng", "người bán", "giảm giá", "hiệu"],
   ["acheter", "vendre", "prix", "argent", "euro", "cher", "magasin", "marché", "supermarché", "payer", "carte", "espèces", "combien", "taille", "client", "vendeu*", "boutique", "soldes", "caisse", "coûte"]),
  ("an-uong", "Ăn uống, nhà hàng", "fork.knife",
   ["ăn", "uống", "bánh", "cà phê", "trà", "nước uống", "nước khoáng", "nước ép", "rượu", "bia", "thịt", "cá", "rau", "trái cây", "táo", "sữa", "bơ", "trứng", "đường kính", "muối", "món", "nhà hàng", "bữa", "thực đơn", "đầu bếp", "nấu", "phô mai", "sô cô la", "kem", "khoai", "gạo", "cơm", "súp", "đói", "khát"],
   ["manger", "boire", "pain", "gâteau", "café", "thé", "eau", "vin", "bière", "viande", "poisson", "légume", "fruit", "pomme", "lait", "beurre", "œuf", "sucre", "sel", "plat", "restaurant", "repas", "menu", "cuisin*", "fromage", "chocolat", "glace", "crêpe", "farine", "petit-déjeuner", "déjeuner", "dîner", "faim", "soif", "recette"]),
  ("thoi-gian", "Thời gian, hẹn gặp", "clock.fill",
   ["giờ", "phút", "ngày", "tuần", "tháng", "một năm", "hằng năm", "buổi sáng", "buổi chiều", "buổi tối", "ban đêm", "đêm", "hôm nay", "ngày mai", "hôm qua", "Chủ nhật", "chủ nhật", "hẹn", "lịch", "muộn", "sớm", "đúng giờ", "mùa", "thường", "luôn", "đôi khi"],
   ["heure", "minute", "jour", "semaine", "mois", "an", "matin", "après-midi", "soir", "nuit", "aujourd'hui", "demain", "hier", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "rendez-vous", "retard", "tôt", "tard", "saison", "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre", "souvent", "toujours", "parfois"]),
  ("thoi-tiet", "Thời tiết, thiên nhiên", "cloud.sun.fill",
   ["thời tiết", "mưa", "nắng", "tuyết", "gió", "lạnh", "nóng", "mây", "bão", "nhiệt độ", "bầu trời", "trời", "cây", "hoa", "rừng", "sông", "cái hồ", "hồ nước", "động vật", "chó", "mèo", "chim", "biển", "núi", "thiên nhiên", "môi trường", "ô nhiễm"],
   ["météo", "il fait", "pluie", "pleut", "soleil", "neige", "vent", "froid", "chaud", "nuage", "orage", "température", "degré", "ciel", "arbre", "fleur", "forêt", "rivière", "lac", "animal", "chien", "chat", "oiseau", "nature", "environnement", "pollution", "campagne"]),
  ("cong-viec", "Công việc, học tập", "briefcase.fill",
   ["công việc", "làm việc", "nghề", "văn phòng", "công ty", "đồng nghiệp", "giám đốc", "sếp", "nhân viên", "lương", "phỏng vấn", "học", "sinh viên", "giáo viên", "lớp", "bài", "trường", "đại học", "thi", "máy tính", "họp", "dự án", "kỹ sư", "bác sĩ", "y tá", "nhà báo", "luật sư", "thư ký", "trợ lý"],
   ["travail", "travailler", "métier", "profession", "bureau", "entreprise", "société", "collègue", "directeur", "chef", "employé", "salaire", "entretien", "étudi*", "professeur", "classe", "leçon", "école", "université", "examen", "ordinateur", "réunion", "projet", "ingénieur", "médecin", "infirmi*", "journaliste", "avocat", "secrétaire", "assistant", "stage", "emploi", "chômage", "CV"]),
  ("suc-khoe", "Sức khỏe, cơ thể", "heart.fill",
   ["sức khỏe", "bệnh", "ốm", "đau", "bác sĩ", "thuốc", "cái đầu", "đau đầu", "bàn tay", "cánh tay", "bàn chân", "cái chân", "mắt", "mũi", "cái miệng", "cái tai", "răng", "lưng", "bụng", "tim", "cơ thể", "mệt", "sốt", "cảm", "khỏe mạnh", "khuôn mặt", "nhà thuốc", "khám"],
   ["santé", "malade", "maladie", "mal", "médecin", "docteur", "médicament", "tête", "main", "bras", "jambe", "pied", "œil", "yeux", "nez", "bouche", "oreille", "dent", "dos", "ventre", "cœur", "corps", "fatigu*", "fièvre", "rhume", "pharmacie", "cheveux", "visage", "grippe"]),
  ("giai-tri", "Giải trí, thể thao, văn hóa", "theatermasks.fill",
   ["thể thao", "bóng", "bơi", "chạy", "đạp xe", "quần vợt", "trượt", "nhạc", "hát", "phim", "rạp", "nhà hát", "cuốn sách", "quyển sách", "đọc", "tranh", "nghệ sĩ", "họa sĩ", "triển lãm", "lễ hội", "buổi hòa nhạc", "trò chơi", "sở thích", "khiêu vũ", "nhảy", "truyền hình", "báo", "internet", "điện thoại", "ảnh", "chụp"],
   ["sport", "football", "foot", "nager", "natation", "courir", "tennis", "ski", "musique", "chanter", "chanson", "film", "cinéma", "théâtre", "livre", "lire", "tableau", "peint*", "artiste", "exposition", "festival", "fête", "concert", "jeu", "loisir", "danse", "danser", "télé", "journal", "internet", "téléphone", "photo", "jouer", "guitare", "piano"]),
  ("ngoai-hinh", "Quần áo, ngoại hình, tính cách", "tshirt.fill",
   ["áo", "quần", "váy", "giày", "mũ", "khăn", "túi", "màu", "đỏ", "xanh", "vàng", "trắng", "đen", "cao", "thấp", "gầy", "béo", "đẹp", "xấu", "trẻ", "già", "tóc", "tính cách", "vui vẻ", "nghiêm túc", "dễ thương", "lịch sự", "nhút nhát", "thông minh", "tốt bụng", "nói nhiều", "mặc"],
   ["vêtement", "chemise", "pantalon", "robe", "jupe", "chaussure", "chapeau", "écharpe", "sac", "couleur", "rouge", "bleu", "vert", "jaune", "blanc", "noir", "gris", "grand", "petit", "mince", "gros", "beau", "belle", "joli", "jeune", "vieux", "porter", "sympa", "gentil", "timide", "sérieux", "intelligent", "bavard", "drôle", "manteau", "pull", "lunettes"]),
  ("cam-xuc", "Cảm xúc, ý kiến", "face.smiling.fill",
   ["thích", "yêu", "ghét", "muốn", "vui", "buồn", "sợ", "giận", "ngạc nhiên", "hạnh phúc", "lo lắng", "chán", "nghĩ", "đồng ý", "phản đối", "ý kiến", "hy vọng", "ước", "tiếc", "hài lòng", "thất vọng", "cảm thấy"],
   ["aimer", "adorer", "détester", "vouloir", "content", "heureu*", "triste", "peur", "colère", "surpris*", "inquiet", "ennui*", "penser", "croire", "d'accord", "avis", "opinion", "espérer", "souhait", "regret", "désir", "déçu", "sentir", "envie"]),
]

def strip(s):
    return unicodedata.normalize("NFC", s.lower().replace("’", "'"))

def words_of(s):
    return re.findall(r"[a-zàâäçéèêëîïôöùûüÿœæ'-]+", strip(s))

def vi_hit(gloss, keys):
    g = " " + unicodedata.normalize("NFC", gloss) + " "
    n = 0
    for k in keys:
        if re.search(r"(?<![\wà-ỹ])" + re.escape(k.strip()) + r"(?![\wà-ỹ])", g):
            n += 1
    return n

def fr_hit(fr, keys):
    w = strip(fr)
    ws = words_of(w)
    n = 0
    for k in keys:
        k = strip(k)
        if k.endswith("*"):
            if any(x.startswith(k[:-1]) for x in ws): n += 1
        elif " " in k or "'" in k:
            if k in w: n += 1
        elif k in ws:
            n += 1
    return n

def load(book):
    base = "FrenchA1/content/a1" if book == 1 else "Taxi2/content/a2"
    j = lambda n: json.load(open(os.path.join(ROOT, base, n)))["items"]
    return j("vocab.json"), j("lessons.json")

def lesson_tag(les, book):
    return les.get("tag") or (les["title_vi"].split(":")[0] + f" (Taxi {book}!)")

def main():
    out = []
    vocab, sents = [], []
    for book in (1, 2):
        v, L = load(book)
        for x in v:
            x = dict(x); x["book"] = book; vocab.append(x)
        for les in L:
            tag = lesson_tag(les, book)
            for st in les.get("steps", []):
                for ln in (st.get("lines") or []):
                    if ln.get("fr") and ln.get("vi"):
                        sents.append({"fr": ln["fr"], "vi": ln["vi"], "tag": tag, "book": book})
                for ex in (st.get("examples") or []):
                    if isinstance(ex, dict) and ex.get("fr") and ex.get("vi"):
                        sents.append({"fr": ex["fr"], "vi": ex["vi"], "tag": tag, "book": book})
    # bỏ câu trùng
    seen = set(); uniq = []
    for s in sents:
        k = strip(s["fr"])
        if k in seen or len(s["fr"]) > 140: continue
        seen.add(k); uniq.append(s)
    sents = uniq

    tw = collections.defaultdict(list)
    for x in vocab:
        scores = []
        for i, (tid, name, icon, vk, fk) in enumerate(TOPICS):
            if tid == "quoc-gia":
                g = x["vi"]
                sc = 9 if re.match(r"(người|nước|thuộc|tiếng) [A-ZĐÁÀẢÃẠĂÂÉÈÊÍÓÔƠÚƯÝ]", g) or re.match(r"(Pháp|Anh|Mỹ|Đức|Ý|Ấn|Áo|Bỉ|Nhật|Trung|Việt|Thụy)", g) else 0
            else:
                sc = vi_hit(x["vi"].split("(")[0], vk) * 2 + fr_hit(x["fr"], fk) * 3
            if sc: scores.append((sc, i))
        scores.sort(reverse=True)
        for sc, i in scores[:2]:
            if sc >= scores[0][0] - 1 and not (TOPICS[scores[0][1]][0] == "quoc-gia" and i != scores[0][1]):
                tw[i].append(x)

    for i, (tid, name, icon, vk, fk) in enumerate(TOPICS):
        ws = tw[i]
        keyset = set()
        for x in ws:
            f = strip(x["fr"])
            if len(f) >= 3: keyset.add(f)
        picked = []
        for s in sents:
            t = " " + " ".join(words_of(s["fr"])) + " "
            hits = [k for k in keyset if (" " + k + " ") in t or (" " + k + "s ") in t or ("'" + k + " ") in t]
            if hits:
                picked.append((len(hits), -abs(len(s["fr"]) - 45), s, sorted(hits, key=len, reverse=True)[:3]))
        picked.sort(key=lambda p: (-p[0], -p[1]))
        chosen = []
        per_tag = collections.Counter()
        for n, _, s, hits in picked:
            if per_tag[s["tag"]] >= 4: continue
            per_tag[s["tag"]] += 1
            chosen.append(dict(s, words=hits))
            if len(chosen) >= 40: break
        chosen.sort(key=lambda s: (s["book"], s["tag"]))
        out.append({
            "id": tid, "name": name, "icon": icon,
            "words": [x["id"] for x in sorted(ws, key=lambda x: (x["book"], strip(x["fr"])))],
            "sentences": chosen,
        })
        print(f"{tid:12} {len(ws):4} từ {len(chosen):3} câu")
    path = os.path.join(ROOT, "ENTSubtitleStudio/French/Chude.json")
    json.dump({"topics": out}, open(path, "w"), ensure_ascii=False, separators=(",", ":"))
    print(path, os.path.getsize(path))

main()
