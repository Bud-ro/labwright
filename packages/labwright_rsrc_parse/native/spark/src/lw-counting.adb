package body Lw.Counting is

   procedure Below_None (Rows : Row_Array; Upto : Offset) is
   begin
      if Upto > 0 then
         Below_None (Rows, Upto - 1);
      end if;
   end Below_None;

   procedure Below_All (Rows : Row_Array; Owners : Offset; Upto : Offset) is
   begin
      if Upto > 0 then
         Below_All (Rows, Owners, Upto - 1);
      end if;
   end Below_All;

   procedure Below_Step (Rows : Row_Array; Owners : Offset; Upto : Offset) is
   begin
      if Upto > 0 then
         Below_Step (Rows, Owners, Upto - 1);
      end if;
   end Below_Step;

   procedure Below_Orders (Rows : Row_Array; Fewer : Offset; More : Offset; Upto : Offset) is
   begin
      if Upto > 0 then
         Below_Orders (Rows, Fewer, More, Upto - 1);
      end if;
   end Below_Orders;

   procedure Count_Grows (Rows : Row_Array; Of_Owner : Offset; Earlier : Offset; Later : Offset) is
   begin
      if Earlier < Later then
         Count_Grows (Rows, Of_Owner, Earlier, Later - 1);
      end if;
   end Count_Grows;

   procedure Count_Steps (Rows : Row_Array; Owners : Offset; At_Row : Offset) is
   begin
      for O in 0 .. Owners - 1 loop
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                Count (Rows, P, At_Row + 1)
                = Count (Rows, P, At_Row) + (if P = Owner_At (Rows, At_Row) then 1 else 0));
      end loop;
   end Count_Steps;

end Lw.Counting;
