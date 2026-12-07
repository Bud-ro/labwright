package Lw.Primitive_Offsets with
  Pure,
  Always_Terminates
is

   Unknown_Offset : constant := -16#8000#;

   subtype Offset is Big range -2 ** 15 .. 2 ** 15 - 1;

   type Offset_Hit is record
      Found : Boolean;
      Dx    : Offset;
      Dy    : Offset;
   end record;

   function Offset_Of (Key : Big; Terminal : Big; Width : Big; Height : Big) return Offset_Hit;

end Lw.Primitive_Offsets;
