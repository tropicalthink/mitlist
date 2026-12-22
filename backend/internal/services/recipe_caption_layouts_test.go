package services

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Captions as TikTok and YouTube send them: flattened onto one line, with
// planners' invisible line ends (~ here), or with the amount after the name.
func TestRecipeTextLayouts(t *testing.T) {
	cases := []struct {
		name, text, title string
		want              []string // section|raw text
		steps             int
	}{
		{
			name:  "the amount after the name, two parts",
			text:  "Written recipe.\n\nIngredients:\n • Boneless chicken 1kg\n • Onions 3-4 medium size (sliced)\n • Salt to taste\nMethods:\nStart by slicing the chicken breast thinly for even and faster cooking.\n\nFor the gravy:\nIngredients:\n • Oil 2 tbsp\n • Butter 2 tbsp\nMethods:\nSet a stock pot on medium heat and add the oil.",
			want:  []string{"|Boneless chicken 1kg", "|Onions 3-4 medium size (sliced)", "|Salt to taste", "For the gravy|Oil 2 tbsp", "For the gravy|Butter 2 tbsp"},
			steps: 2, title: "Written",
		},
		{
			name:  "amounts inside brackets",
			text:  "Creamy Chicken 💍 Ingredients: - 4 chicken breasts - 50g (1.8 oz) butter - 500ml (approx. 17 fl oz) chicken stock - 1 tsp chili flakes (or 1 tsp chopped fresh chili) Method: 1. Season the chicken well on both sides. 2. Sear until golden.",
			want:  []string{"|4 chicken breasts", "|50g (1.8 oz) butter", "|500ml (approx. 17 fl oz) chicken stock", "|1 tsp chili flakes (or 1 tsp chopped fresh chili)"},
			steps: 2, title: "Creamy Chicken",
		},
		{
			name:  "a heading without a colon before the first step",
			text:  "Garlic Spaghetti 🧄 Lightly spicy, and so comforting 🫠 Ingredients -8 oz spaghetti -2 garlic cloves -Parmesan, for serving (optional) Instructions 1.Bring a large pot of salted water to a boil. 2. Heat the oil gently.",
			want:  []string{"|8 oz spaghetti", "|2 garlic cloves", "|Parmesan, for serving (optional)"},
			steps: 2, title: "Garlic Spaghetti",
		},
		{
			name:  "a numbered ingredient list",
			text:  "Sweet chili chicken  1. 600 grams chicken thighs or chicken breast - I used 6 chicken thighs  2. 1 teaspoon salt, black pepper  3. 1 egg  4. Oil for frying  Sauce : double for extra  1. 1 tablespoon minced garlic  2. 1/4 cup soy sauce  Serve :  White rice  1. Cut the chicken into bite size pieces  2. Season with all items listed under chicken.",
			want:  []string{"|600 grams chicken thighs or chicken breast (I used 6 chicken thighs)", "|1 teaspoon salt, black pepper", "|1 egg", "|Oil for frying", "Sauce|1 tablespoon minced garlic", "Sauce|1/4 cup soy sauce", "Serve|White rice"},
			steps: 2, title: "Sweet chili chicken",
		},
		{
			name:  "invisible line ends",
			text:  "This recipe serves 4~ ~ For the chicken~ 800g chicken breasts, cubed~ 4 cloves garlic, finely diced~ ~ For the curry ~ 300g onions, chopped~ 1/2 tbsp olive oil~ Coriander~ ~ 1. Combine the marinade with the chicken~ 2. Blend the onions to form a paste~ ~ Per serving~ protein - 53g~",
			want:  []string{"For the chicken|800g chicken breasts, cubed", "For the chicken|4 cloves garlic, finely diced", "For the curry|300g onions, chopped", "For the curry|1/2 tbsp olive oil", "For the curry|Coriander"},
			steps: 2, title: "This recipe serves 4",
		},
		{
			name:  "everything run together",
			text:  "Finally in captions!  Ingredients: 350g chicken 2 tbsp olive oil 4-5 cloves garlic For the rice: 1 onion 3 cloves of garlic - minced 1 tsp chilli powder Salt to taste 👌",
			want:  []string{"|350g chicken", "|2 tbsp olive oil", "|4-5 cloves garlic", "For the rice|1 onion", "For the rice|3 cloves of garlic, minced", "For the rice|1 tsp chilli powder", "For the rice|Salt to taste"},
			title: "Finally in captions",
		},
		{
			name:  "capital headings and EACH",
			text:  "A simple dinner idea! CREAM CHEESE CHICKEN | Serves 4 INGREDIENTS ➡️CHICKEN: 2x 250g Chicken Breasts 1/2 tsp EACH: Smoked Paprika, Salt ➡️SAUCE: 2 Shallots 180ml Chicken Stock METHOD 1️⃣Slice each breast through the centre. 2️⃣Fry until golden.",
			want:  []string{"CHICKEN|2x 250g Chicken Breasts", "CHICKEN|1/2 tsp each Smoked Paprika, Salt", "SAUCE|2 Shallots", "SAUCE|180ml Chicken Stock"},
			steps: 2, title: "CREAM CHEESE CHICKEN",
		},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			r, err := ParseRecipeText(strings.ReplaceAll(c.text, "~", string(rune(0x2060))))
			require.NoError(t, err)
			var got []string
			for _, i := range r.Ingredients {
				got = append(got, i.Section+"|"+i.RawText)
			}
			assert.Equal(t, c.want, got)
			steps := 0
			if r.InstructionsMD != "" {
				steps = len(strings.Split(r.InstructionsMD, "\n"))
			}
			assert.Equal(t, c.steps, steps, r.InstructionsMD)
			assert.Equal(t, c.title, r.Title)
		})
	}
	r, err := ParseRecipeText(cases[0].text)
	require.NoError(t, err)
	assert.InDelta(t, 1, r.Ingredients[0].Quantity, 0.001)
	assert.Equal(t, "Boneless chicken", r.Ingredients[0].Name)
}
