with Lw.Utf8;    use Lw.Utf8;
with Lw.Sorting;

package body Lw.Utf8_Texts is

   Word_Shift : constant := 2 ** 32;

   function Key_Of (S : Span) return U64 is (U64 (S.First) * Word_Shift + U64 (S.Len));

   function Span_Of (Key : U64) return Span is ((First => U32 (Key / Word_Shift), Len => U32 (Key mod Word_Shift)));

   procedure Gather
     (Spans : in out Span_Array;
      Count : Length;
      Pool  : Byte_Array;
      Keys  : in out U64_Array;
      Order : in out U32_Array;
      Kept  : out Length;
      Bound : out Big)
   is
      High : Length := 0;
      S    : Span;
      Key  : U64;
   begin
      for I in 0 .. Count - 1 loop
         pragma Loop_Invariant (High <= I);
         S := Spans (I);
         if Fits (Pool'Length, Big (S.First), Big (S.Len)) and then Has_High (Pool, S) then
            Keys (High) := Key_Of (S);
            High := High + 1;
         end if;
      end loop;
      Lw.Sorting.Sort (Order, Keys, High);
      Kept := 0;
      Bound := 0;
      for I in 0 .. High - 1 loop
         pragma Loop_Invariant (Kept <= I and then Bound in 0 .. Bound_Cap);
         Key := Keys (Big (Order (I)));
         if Kept = 0 or else Key /= Key_Of (Spans (Kept - 1)) then
            Spans (Kept) := Span_Of (Key);
            Kept := Kept + 1;
            Bound := Big'Min (Bound_Cap, Bound + Max_Growth * Big (Key mod Word_Shift));
         end if;
      end loop;
   end Gather;

   procedure Build
     (Table  : Page_Words;
      Spans  : Span_Array;
      Kept   : Length;
      Pool   : Byte_Array;
      E      : Encoding;
      Rows   : in out Utf8_Text_Row_Array;
      Extra  : in out Byte_Array;
      Used   : out Length;
      Result : out Outcome)
   is
      S     : Span;
      Start : Length;
      Read  : Lw.Utf8.Outcome;
   begin
      Used := 0;
      Result := Built;
      for I in 0 .. Kept - 1 loop
         pragma Loop_Invariant (Used <= Extra'Length);
         S := Spans (I);
         if not Fits (Pool'Length, Big (S.First), Big (S.Len)) then
            Result := Invalid;
            return;
         end if;
         if E = Utf_8 and then Valid_Utf_8 (Pool, Big (S.First), Big (S.Len)) then
            Rows (I) := (Source => S, Utf8 => S);
         else
            Start := Used;
            Convert (Table, E, Pool, S, Extra, Used, Read);
            if Read = Lw.Utf8.No_Room then
               Result := No_Room;
               return;
            end if;
            if Pool'Length + Used > U32_Last then
               Result := Too_Large;
               return;
            end if;
            Rows (I) := (Source => S, Utf8 => (First => U32 (Pool'Length + Start), Len => U32 (Used - Start)));
         end if;
      end loop;
   end Build;

end Lw.Utf8_Texts;
