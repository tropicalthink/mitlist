package storm

import "time"

// The households of the first week, as people live: Monday 1 March 2027 is
// day 0. Everything someone does here is what the app sends when they do it.

// couple: Anna starts a list on her phone, Ben opens her link in his browser
// and gets the app on Wednesday. They shop, cook, pay and clean.
func (wk *week) couple() {
	h := wk.home("couple", "Linden 4", "Europe/Berlin", "EUR")
	anna, ben := h.soul("Anna", "de", "phone"), h.soul("Ben", "en", "browser")
	h.on(0, "18:05", func() { anna.starts(); anna.adds("Groceries", "Milch", "Brot", "Eier", "Tomaten", "Nudeln") })
	h.on(0, "18:50", func() { ben.joins(anna); ben.adds("Groceries", "Coffee") })
	h.on(0, "19:25", func() { ben.shops("Groceries", 2340) })
	h.on(1, "08:15", func() { anna.adds("Groceries", "Joghurt", "Bananen") })
	h.on(1, "12:30", func() { ben.adds("Groceries", "Beer", "Olives", "Bread") })
	h.on(1, "19:00", func() {
		anna.saves()
		anna.chore("Müll", "weekly", h.moment(3, 0, 0), anna, ben)
		anna.chore("Spülmaschine", "daily", h.moment(2, 0, 0), ben, anna)
		anna.leaves()
	})
	h.on(1, "19:40", func() { anna.shops("Groceries", 1890) })
	h.on(2, "07:50", func() { ben.how = "phone"; ben.phone() })
	h.on(2, "18:30", func() {
		ben.recipe("Lasagne", "Minced meat", "Pasta sheets", "Tomatoes")
		ben.recipe("Curry", "Chickpeas", "Coconut milk", "Rice")
		ben.plans(map[int]string{3: "Lasagne", 5: "Curry"})
		ben.adds("Groceries", "Minced meat", "Pasta sheets", "Chickpeas", "Coconut milk", "Rice")
	})
	h.on(2, "20:10", func() { ben.doesChores() })
	h.on(3, "08:05", func() { anna.adds("Groceries", "Milch") })
	h.on(3, "18:20", func() { anna.shops("Groceries", 4120) })
	h.on(3, "20:00", func() { anna.doesChores() })
	h.on(4, "12:10", func() { anna.pays("Strom", 6000); anna.bill("Miete", 98000, h.moment(5, 12, 0)) })
	h.on(4, "20:15", func() { ben.doesChores(); ben.settles(anna, 3000) })
	h.on(4, "20:40", func() { anna.answers(ben, "confirm") })
	h.on(5, "10:30", func() { anna.adds("Groceries", "Kaffee", "Butter"); anna.pins("Klempner anrufen", h.moment(7, 8, 30)) })
	h.on(5, "11:45", func() { ben.shops("Groceries", 980) })
	h.on(6, "16:00", func() { anna.doesChores(); anna.adds("Groceries", "Hafermilch", "Zwiebeln") })
	h.on(7, "18:30", func() { ben.shops("Groceries", 1560) })
}

// flatmates: Mia signs up with an address, Tom and Lea come by link. Tom goes
// quiet on Wednesday night. Lea adds things at midnight.
func (wk *week) flatmates() {
	h := wk.home("flatmates", "Flat 3B", "Europe/London", "GBP")
	mia, tom, lea := h.soul("Mia", "en", "phone"), h.soul("Tom", "en", "phone"), h.soul("Lea", "de", "phone")
	h.on(0, "18:20", func() {
		mia.signsUp()
		h.id = mia.do("POST", "/groups", m{"name": h.name, "currency": h.currency, "time_zone": h.zone.String()}).field("id")
		h.list(mia, "Groceries", "shopping")
		mia.adds("Groceries", "Washing up liquid", "Milk", "Loo roll")
	})
	h.on(0, "18:40", func() { tom.joins(mia); tom.opens("Groceries") })
	h.on(0, "21:15", func() { lea.joins(mia); lea.adds("Groceries", "Hafermilch") })
	h.on(1, "08:40", func() { mia.pays("Internet", 3600); mia.pays("Council tax", 14200) })
	h.on(1, "18:10", func() {
		mia.chore("Dishes", "daily", h.moment(2, 0, 0), mia, tom, lea)
		mia.chore("Bins", "weekly", h.moment(3, 0, 0), tom, lea, mia)
		mia.chore("Bathroom", "weekly", h.moment(5, 0, 0), lea, mia, tom)
	})
	h.on(1, "22:45", func() { tom.pays("Pizza", 2700) })
	h.on(1, "23:50", func() { lea.adds("Groceries", "Tofu", "Nudeln") })
	h.on(2, "13:00", func() { tom.shops("Groceries", 1930) })
	// The bathroom was a chore of its own for a day.
	h.on(2, "19:30", func() {
		mia.doesChores()
		mia.settles(tom, 1200)
		mia.plansCleaning(h.moment(5, 0, 0), "Bathroom", "Kitchen", "Bathroom", "Hall")
	})
	h.on(2, "21:10", func() { tom.answers(mia, "confirm") }) // the last anyone sees of Tom
	h.on(3, "17:00", func() { lea.adds("Groceries", "Bananen", "Joghurt", "Reis", "Linsen") })
	h.on(3, "17:20", func() { mia.adds("Groceries", "Eggs") })
	h.on(3, "19:00", func() { mia.shops("Groceries", 2210) })
	h.on(4, "18:00", func() { lea.doesChores(); lea.saves() })
	h.on(4, "20:30", func() { lea.settles(mia, 4500) })
	h.on(4, "20:45", func() { mia.answers(lea, "decline") })
	h.on(5, "11:00", func() { mia.doesChores(); lea.doesChores() })
	h.on(5, "15:00", func() { mia.pins("Landlord comes Tuesday at 10", time.Time{}) })
	h.on(6, "12:00", func() { lea.adds("Groceries", "Brot"); lea.pays("Putzmittel", 890) })
	h.on(6, "19:00", func() { mia.doesChores() })
	h.on(7, "19:10", func() { mia.doesChores(); mia.shops("Groceries", 1475) })
}

// family: Carmen keeps the list, Luis cooks, Sara has chores. Pablo and
// grandmother Rosa only read.
func (wk *week) family() {
	h := wk.home("family", "Casa Ruiz", "Europe/Madrid", "EUR")
	carmen, luis, sara := h.soul("Carmen", "es", "phone"), h.soul("Luis", "es", "phone"), h.soul("Sara", "es", "phone")
	pablo, rosa := h.soul("Pablo", "es", "phone"), h.soul("Rosa", "es", "browser")
	h.on(0, "18:00", func() { carmen.starts(); carmen.adds("Groceries", "Leche", "Pan", "Huevos") })
	h.on(0, "18:15", func() { luis.joins(carmen); luis.opens("Groceries") })
	h.on(0, "18:30", func() { sara.joins(carmen); sara.adds("Groceries", "Cereales") })
	h.on(0, "20:00", func() { pablo.joins(carmen); pablo.opens("Groceries") })
	h.on(1, "10:30", func() { rosa.joins(carmen); rosa.opens("Groceries") })
	h.on(1, "09:00", func() { carmen.adds("Groceries", "Tomates") })
	h.on(1, "13:30", func() { carmen.adds("Groceries", "Aceite", "Sal") })
	h.on(1, "18:45", func() { carmen.shops("Groceries", 0) })
	h.on(1, "21:00", func() {
		luis.recipe("Tortilla", "Huevos", "Patatas", "Cebolla")
		luis.recipe("Lentejas", "Lentejas", "Chorizo", "Zanahorias")
		luis.recipe("Paella", "Arroz", "Pollo", "Judías verdes")
		luis.plans(map[int]string{2: "Tortilla", 3: "Lentejas", 6: "Paella"})
	})
	h.on(1, "21:20", func() { luis.adds("Groceries", "Patatas", "Cebolla", "Lentejas", "Chorizo", "Zanahorias") })
	h.on(2, "09:10", func() { carmen.adds("Groceries", "Leche") })
	h.on(2, "17:00", func() {
		carmen.chore("Poner la mesa", "daily", h.moment(3, 0, 0), sara, pablo)
		carmen.chore("Sacar la basura", "daily", h.moment(3, 0, 0), luis, sara)
	})
	h.on(2, "17:40", func() { carmen.shops("Groceries", 0); carmen.saves() })
	h.on(3, "09:05", func() { carmen.adds("Groceries", "Yogures", "Manzanas") })
	h.on(3, "13:10", func() { carmen.adds("Groceries", "Detergente") })
	h.on(3, "20:30", func() { sara.doesChores(); luis.doesChores() })
	h.on(4, "09:20", func() { carmen.adds("Groceries", "Pan") })
	h.on(4, "18:00", func() { luis.shops("Groceries", 0) })
	h.on(4, "20:30", func() { sara.doesChores(); pablo.opens("Groceries") })
	h.on(5, "10:00", func() { carmen.adds("Groceries", "Arroz", "Pollo", "Judías verdes") })
	h.on(5, "12:00", func() { carmen.shops("Groceries", 0) })
	h.on(5, "20:30", func() { sara.doesChores(); luis.doesChores() })
	h.on(6, "11:00", func() { carmen.pins("Cumple de la abuela el sábado", h.moment(7, 19, 0)) })
	h.on(6, "20:30", func() { luis.doesChores() })
	h.on(7, "09:15", func() { carmen.adds("Groceries", "Leche", "Fruta") })
	h.on(7, "18:00", func() { carmen.shops("Groceries", 0); rosa.opens("Groceries") })
}

// fourteen: a house with a kitchen for all. Most use Groceries, some keep the
// Supplies; money is a few people at a time.
func (wk *week) fourteen() {
	h := wk.home("fourteen", "Weesperhuis", "Europe/Amsterdam", "EUR")
	names := []string{"Daan", "Emma", "Sem", "Lotte", "Finn", "Julia", "Bram", "Noor", "Milan", "Sofie", "Thijs", "Fleur", "Jesse", "Anouk"}
	var all []*soul
	for i, name := range names {
		lang, how := "nl", "phone"
		if i%4 == 3 {
			lang = "en"
		}
		if i%5 == 4 {
			how = "browser"
		}
		all = append(all, h.soul(name, lang, how))
	}
	daan := all[0]
	h.on(0, "18:00", func() { daan.starts(); h.list(daan, "Supplies", "shopping"); daan.adds("Groceries", "Rijst", "Uien") })
	for i, p := range all[1:] {
		// Twelve come the first evening, one the next day, as the link goes
		// round the house chat.
		day, clock := 0, h.moment(0, 18, 4+i*7).Format("15:04")
		if i == 12 {
			day, clock = 1, "12:00"
		}
		h.on(day, clock, func() { p.joins(daan); p.opens("Groceries") })
	}
	h.on(1, "17:00", func() {
		daan.chore("Keuken", "daily", h.moment(2, 0, 0), all...)
		daan.chore("Badkamer boven", "weekly", h.moment(3, 0, 0), all[:7]...)
		daan.chore("Badkamer beneden", "weekly", h.moment(4, 0, 0), all[7:]...)
		daan.chore("Vuilnis", "weekly", h.moment(4, 0, 0), all...)
	})
	things := []string{"Melk", "Brood", "Kaas", "Koffie", "Pasta", "Appels", "Eieren", "Boter", "Thee", "Wc-papier", "Afwasmiddel", "Bier", "Havermout", "Pindakaas"}
	for day := 1; day <= 7; day++ {
		for turn, clock := range []string{"08:20", "12:40", "17:30", "17:50", "21:40"} {
			who := all[(day*5+turn*3)%14]
			list := "Groceries"
			if turn == 1 {
				list = "Supplies"
			}
			h.on(day, clock, func() { who.adds(list, things[(day+turn)%14], things[(day+turn+1+day%5)%14]) })
		}
		h.on(day, "18:15", func() {
			cook := all[(day*3)%14]
			cook.shops("Groceries", int64(1800+day*130))
		})
		h.on(day, "20:00", func() {
			all[(day*4+1)%14].pays("Borrel", 2400, all[(day*4+1)%14], all[(day*4+2)%14], all[(day*4+3)%14])
		})
		h.on(day, "20:30", func() {
			for i, p := range all {
				if i%3 != 1 { // a third of them forget
					p.doesChores()
				}
			}
		})
	}
	h.on(6, "13:00", func() { daan.pins("Huisvergadering dinsdag 20:00", h.moment(7, 18, 0)) })
}

// answers a payment another person says they made.
func (s *soul) answers(from *soul, verdict string) {
	var payment string
	if err := s.h.wk.w.db.QueryRow(s.h.wk.t.Context(), "SELECT id::text FROM settlements WHERE group_id = $1 AND from_user_id = $2 AND to_user_id = $3 AND status = 'pending' ORDER BY created_at DESC LIMIT 1",
		s.h.id, from.id, s.id).Scan(&payment); err != nil {
		s.h.wk.t.Fatal(err)
	}
	s.do("POST", "/finance/settlements/"+payment+"/"+verdict, nil)
}
