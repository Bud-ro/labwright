package body Lw.Declared_Layouts is

   function Pack (L : Field_List) return Description is
      D : Description := (Count => L'Length, Items => [others => (K => Zeros, others => <>)]);
   begin
      for I in L'Range loop
         D.Items (I) := L (I);
      end loop;
      return D;
   end Pack;

end Lw.Declared_Layouts;
