with Lw.Rows;

package Lw.Structure_Work with
  Pure,
  Always_Terminates
is

   type Structure_Kind is
     (Other, For_Loop, While_Loop, Case_Kind, Stacked_Sequence, Flat_Sequence, Disable, Event, Timed_Loop, In_Place,
      Math_Script);

   function Code (K : Structure_Kind) return U32 is (U32 (Structure_Kind'Pos (K)));

   type Bound is (Single, Inclusive, Open);

   function Code (B : Bound) return U8 is (U8 (Bound'Pos (B)));

   Bound_Value : constant array (Bound) of U32 := [Single => 0, Inclusive => 1, Open => 3];

   type Text_Form is (Number_Form, Text, Packed_Text);

   function Code (F : Text_Form) return U16 is (U16 (Text_Form'Pos (F)));

   No_Default_Frame : constant := 255;
   First_Frame_Default : constant := 0;
   Shown_Mask : constant U32 := 16#7fff_ffff#;
   Frame_Disabled : constant U32 := 1;

   type Selector is record
      Low        : I32;
      High       : I32;
      Low_Bound  : U32;
      High_Bound : U32;
      Frame      : U32;
   end record with
     Convention => C;

   No_Selector : constant Selector := (0, 0, 0, 0, 0);

   type Selector_Array is array (Index range <>) of Selector;

   type Pool_String is record
      Text    : Lw.Rows.Span;
      Packed  : U32;
      Is_Span : Boolean;
   end record with
     Convention => C;

   type Pool_String_Array is array (Index range <>) of Pool_String;

end Lw.Structure_Work;
