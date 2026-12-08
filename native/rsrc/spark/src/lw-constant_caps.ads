with Lw.Graph_Calls; use Lw.Graph_Calls;

package Lw.Constant_Caps with
  Always_Terminates
is

   procedure First_Caps (Derived_Texts : U64; Caps : out Count_Slots) with
     Export, Convention => C, External_Name => "lw_spark_constant_first_caps";

   procedure Grow_Caps (Derived_Texts : U64; Caps : in out Count_Slots; Ok : out U32) with
     Export, Convention => C, External_Name => "lw_spark_constant_grow_caps";

end Lw.Constant_Caps;
