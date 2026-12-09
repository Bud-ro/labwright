with Lw.Rows; use Lw.Rows;

package Lw.Container_Relabel with
  Pure,
  Ghost,
  Always_Terminates
is

   function Layout_Kept (S1 : Section_Array; S2 : Section_Array) return Boolean is
     (S1'First = 0 and then S2'First = 0 and then S1'Length = S2'Length
      and then (for all R in S1'Range =>
                  S2 (R).Tag = S1 (R).Tag and then S2 (R).Id = S1 (R).Id and then S2 (R).Name = S1 (R).Name
                  and then S2 (R).Data_Order = S1 (R).Data_Order and then S2 (R).Name_Order = S1 (R).Name_Order));

end Lw.Container_Relabel;
