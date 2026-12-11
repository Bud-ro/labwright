package body Lw.Class_Roles is

   function Key_Of (Heap : U16; Code : U16) return U32 is (U32 (Heap) * U16_Modulus + U32 (Code));

   function Role_Of (Classes : Class_Row_Array; Kind : Heap_Kind; Code : U16) return Role is
      Key : constant U32 := Key_Of (U16 (Heap_Kind'Pos (Kind)), Code);
      Lo  : Big := 0;
      Hi  : Big := Classes'Length;
      Mid : Big;
      C   : Class_Row;
   begin
      while Lo < Hi loop
         pragma Loop_Invariant (0 <= Lo and then Lo < Hi and then Hi <= Classes'Length);
         pragma Loop_Variant (Decreases => Hi - Lo);
         Mid := Lo + (Hi - Lo) / 2;
         C := Classes (Mid);
         if Key_Of (C.Heap, C.Code) = Key then
            return (if C.Role <= Role'Pos (Role'Last) then Role'Val (C.Role) else Unknown_Role);
         elsif Key_Of (C.Heap, C.Code) < Key then
            Lo := Mid + 1;
         else
            Hi := Mid;
         end if;
      end loop;
      return Unknown_Role;
   end Role_Of;

end Lw.Class_Roles;
