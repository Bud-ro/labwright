package body Lw.Path_Parts is

   Type_At       : constant := 0;
   Count_At      : constant := 2;
   Components_At : constant := 4;
   Byte_Unit     : constant := 256;

   function Be16 (Pool : Byte_Array; At_Offset : Big) return Big is
     (Big (Pool (At_Offset)) * Byte_Unit + Big (Pool (At_Offset + 1)))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, 2);

   procedure Decode
     (Pool  : Byte_Array;
      S     : Span;
      Parts : in out Text_Array;
      P     : in out Part_State;
      Base  : out Path_Base)
   is
      At_Offset : constant Big := Big (S.First);
      Len       : constant Big := Big (S.Len);
      Mark      : constant Length := P.Made;
      Pos       : Big := Components_At;
      Count     : Big;
      Raw       : Big;
      Item      : Big;
   begin
      Base := Other_Base;
      if Len < Components_At then
         return;
      end if;
      Count := Be16 (Pool, At_Offset + Count_At);
      for I in 1 .. Count loop
         pragma Loop_Invariant (Pos in Components_At .. Len and then P.Made <= Parts'Length and then Mark <= P.Made);
         if Pos >= Len then
            P.Made := Mark;
            return;
         end if;
         Item := Big (Pool (At_Offset + Pos));
         if Pos + 1 + Item > Len then
            P.Made := Mark;
            return;
         end if;
         if P.Made = Parts'Length then
            P.Failed := True;
            P.Made := Mark;
            return;
         end if;
         Parts (P.Made) := (Content => (First => U32 (At_Offset + Pos + 1), Len => U32 (Item)));
         P.Made := P.Made + 1;
         Pos := Pos + 1 + Item;
      end loop;
      Raw := Be16 (Pool, At_Offset + Type_At);
      Base := (if Raw < Path_Base'Pos (Other_Base) then Path_Base'Val (Raw) else Other_Base);
   end Decode;

end Lw.Path_Parts;
