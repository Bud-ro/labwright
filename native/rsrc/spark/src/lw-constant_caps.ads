with Lw.Graph_Calls; use Lw.Graph_Calls;

package Lw.Constant_Caps with
  Always_Terminates
is

   procedure First_Caps (Derived_Texts : U64; Caps : out Count_Slots);

   procedure Grow_Caps (Derived_Texts : U64; Caps : in out Count_Slots; Ok : out Boolean);

end Lw.Constant_Caps;
