with Lw.Rules;      use Lw.Rules;
with Lw.Container;  use Lw.Container;
with Lw.Cursor;     use Lw.Cursor;
with Lw.Heap_Write;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Sorting;
with Lw.Type_Write; use Lw.Type_Write;
with Lw.Typed;
with Lw.Container_Layout;

package body Lw.Emit is

   No_Mark : constant Extent_Row := (Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0);

   procedure Index_Body_Deviations
     (Deviations : Deviation_Table;
      Heaps      : Big;
      Types      : Big;
      Type_Dev   : in out Lw.Words;
      Heap_Dev   : in out Words;
      Ok         : out Boolean)
   with
     Pre => Heaps in 0 .. Heap_Dev'Length and then Types in 0 .. Type_Dev'Length
   is
      Dev : Deviation_Row;
      Row : Big;
   begin
      Ok := True;
      for H in 0 .. Heaps - 1 loop
         Heap_Dev (H) := None;
      end loop;
      for T in 0 .. Types - 1 loop
         Type_Dev (T) := None;
      end loop;
      for D in Deviations'Range loop
         Dev := Deviations (D);
         Row := Big (Dev.Row);
         if Dev.Rule = Code (Heap_Length) then
            if Row >= Heaps then
               Ok := False;
               return;
            end if;
            Heap_Dev (Row) := U32 (D);
         elsif Dev.Rule = Code (Type_Length) and then Row < Types then
            Type_Dev (Row) := U32 (D);
         end if;
      end loop;
   end Index_Body_Deviations;

   function Dev_Span (Deviations : Deviation_Table; D : U32) return Span is
     (if Big (D) < Deviations'Length then Deviations (Big (D)).Content else Empty);

   procedure Heap_Length_Of
     (Heap : Heap_Row; Records : Record_Table; Items : Item_Table; Len : out Big; Ok : out Boolean)
   with
     Post => (if Ok then Len in 0 .. 2 ** 40)
   is
   begin
      Heap_Write.Body_Len
        (Records, Big (Heap.Records_First), Big (Heap.Records_Count), Items, Big (Heap.Tail.Len), Len, Ok);
   end Heap_Length_Of;

   procedure Write_Heap
     (Heap       : Heap_Row;
      Length_Dev : U32;
      Records    : Record_Table;
      Items      : Item_Table;
      Deviations : Deviation_Table;
      Pool       : Bytes;
      Scopes     : in out Words;
      Target     : in out Bytes;
      At_Offset  : Big;
      Len        : Big;
      Ok         : in out Boolean)
   with
     Pre => Fits (Target'Length, At_Offset, Len)
   is
      Done : Boolean;
   begin
      if not Ok then
         return;
      end if;
      Heap_Write.Write_Body
        (Records, Big (Heap.Records_First), Big (Heap.Records_Count), Items, Pool, Heap.Tail,
         Dev_Span (Deviations, Length_Dev), Length_Dev /= None, Scopes, Target, At_Offset, Len, Done);
      Ok := Done;
   end Write_Heap;

   procedure Heap_Body
     (Heap_Index : Big;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Deviations : Deviation_Table;
      Pool       : Bytes;
      Scopes     : in out Words;
      Target     : in out Bytes;
      Total      : out Big;
      State      : out Status)
   is
      Length_Dev : U32 := None;
      Ok         : Boolean;
      Dev        : Deviation_Row;
   begin
      Total := 0;
      if Heap_Index >= Heaps'Length then
         State := Invalid;
         return;
      end if;
      for D in Deviations'Range loop
         Dev := Deviations (D);
         if Dev.Rule = Code (Heap_Length) and then Big (Dev.Row) = Heap_Index then
            Length_Dev := U32 (D);
         end if;
      end loop;
      Heap_Length_Of (Heaps (Heap_Index), Records, Items, Total, Ok);
      if not Ok then
         State := Invalid;
         return;
      end if;
      if Total > U32_Last then
         State := Too_Large;
         return;
      end if;
      if Total > Target'Length then
         State := Too_Small;
         return;
      end if;
      Write_Heap (Heaps (Heap_Index), Length_Dev, Records, Items, Deviations, Pool, Scopes, Target, 0, Total, Ok);
      State := (if Ok then Emit.Ok else Invalid);
   end Heap_Body;

   procedure Measure_Payloads
     (Sections   : Section_Table;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Opaques    : Opaque_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Pool       : Bytes;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Ext_Len    : Lw.Words;
      Payloads   : in out Lw.Words;
      State      : in out Status)
   with
     Pre => Sections'Length <= Ext_Len'Length and then Sections'Length <= Payloads'Length
   is
      S   : Section_Row;
      Len : Big;
      Ok  : Boolean;
   begin
      for R in Sections'Range loop
         S := Sections (R);
         if Ext_Len (R) /= None then
            Payloads (R) := Ext_Len (R);
         elsif S.Body_Table = Code (T_Heap) then
            if Big (S.Head) >= Heaps'Length then
               State := Invalid;
               return;
            end if;
            Heap_Length_Of (Heaps (Big (S.Head)), Records, Items, Len, Ok);
            if not Ok then
               State := Invalid;
               return;
            end if;
            if Len > U32_Last then
               State := Too_Large;
               return;
            end if;
            Payloads (R) := U32 (Len);
         elsif Typed.Is_Typed (S.Body_Table) then
            declare
               Encoder : Sink := (Pos => 0, Ok => True, Writing => False, Recording => False, Mark_Count => 0);
               No_Bytes : Bytes (0 .. 0) := [0];
               No_Marks : Extent_Table (0 .. 0) := [No_Mark];
            begin
               Typed.Encode_Section
                 (S, Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows, Heap_Types, 0, No_Bytes,
                  No_Marks, Encoder);
               if not Encoder.Ok or else Encoder.Pos > U32_Last or else No_Bytes (0) /= 0
                 or else No_Marks (0).Len /= 0
               then
                  State := Invalid;
                  return;
               end if;
               Payloads (R) := U32 (Encoder.Pos);
            end;
         else
            if Big (S.Head) >= Opaques'Length then
               State := Invalid;
               return;
            end if;
            Payloads (R) := Opaques (Big (S.Head)).Content.Len;
         end if;
      end loop;
   end Measure_Payloads;

   procedure Put_Dev
     (Target : in out Bytes; Pos : in out Big; Limit : Big; Pool : Bytes; Deviations : Deviation_Table; D : U32;
      Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0,
     Post => Pos >= 0
   is
   begin
      Put_Bytes (Target, Pos, Limit, Pool, Big (Dev_Span (Deviations, D).First), Dev_Len (Deviations, D), Ok);
   end Put_Dev;

   procedure Write_Header
     (File : Rows.File_Row; Shape : Frame; N : Big; Files : File_Devs; Deviations : Deviation_Table; Pool : Bytes;
      Target : in out Bytes; Pos : out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Framed (Shape, N),
     Post => Pos >= 0
   is
   begin
      Pos := 0;
      Put_Bytes (Target, Pos, Limit, Magic, 0, Magic'Length, Ok);
      Put16 (Target, Pos, Limit, File.Format, Ok);
      Put32 (Target, Pos, Limit, File.Kind, Ok);
      Put32 (Target, Pos, Limit, File.Creator, Ok);
      Put32 (Target, Pos, Limit, U32 (Shape.Info), Ok);
      Put32 (Target, Pos, Limit, U32 (Info_Size (Shape, N)), Ok);
      Put32 (Target, Pos, Limit, Data_Offset, Ok);
      if Files (Data_Size) /= None then
         Put_Dev (Target, Pos, Limit, Pool, Deviations, Files (Data_Size), Ok);
      else
         Put32 (Target, Pos, Limit, U32 (Shape.Info - Data_Offset), Ok);
      end if;
      if Files (Data_Lead) /= None then
         Put_Dev (Target, Pos, Limit, Pool, Deviations, Files (Data_Lead), Ok);
      end if;
   end Write_Header;

   procedure Write_Data
     (Sections   : Section_Table;
      Deviations : Deviation_Table;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Opaques    : Opaque_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Type_Dev   : Lw.Words;
      Pool       : Bytes;
      Ext        : Bytes;
      Ext_At     : Words;
      Ext_Len    : Words;
      Order      : Words;
      Sec_Rels   : Words;
      Gap_Dev    : Words;
      Payloads   : Words;
      Heap_Dev   : Words;
      Scopes     : in out Words;
      Target     : in out Bytes;
      Pos        : in out Big;
      Limit      : Big;
      Ok         : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0
       and then Sections'Length <= Order'Length and then Sections'Length <= Sec_Rels'Length
       and then Sections'Length <= Gap_Dev'Length and then Sections'Length <= Payloads'Length
       and then Sections'Length <= Ext_At'Length and then Sections'Length <= Ext_Len'Length,
     Post => Pos >= 0
   is
      N   : constant Big := Sections'Length;
      R   : Big;
      S   : Section_Row;
      Gap : U32;
   begin
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Pos >= 0);
         R := Big (Order (K));
         if R >= N then
            Ok := False;
            return;
         end if;
         S := Sections (R);
         if Big (Sec_Rels (R)) /= Pos - Data_Offset then
            Ok := False;
            return;
         end if;
         Put32 (Target, Pos, Limit, Payloads (R), Ok);
         if Ext_Len (R) /= None then
            Put_Bytes (Target, Pos, Limit, Ext, Big (Ext_At (R)), Big (Ext_Len (R)), Ok);
         elsif S.Body_Table = Code (T_Heap) then
            if Big (S.Head) < Heaps'Length and then Big (S.Head) < Heap_Dev'Length
              and then Fits (Target'Length, Pos, Big (Payloads (R))) and then Pos + Big (Payloads (R)) <= Limit
            then
               Write_Heap (Heaps (Big (S.Head)), Heap_Dev (Big (S.Head)), Records, Items, Deviations, Pool, Scopes,
                           Target, Pos, Big (Payloads (R)), Ok);
               Pos := Pos + Big (Payloads (R));
            else
               Ok := False;
            end if;
         elsif Typed.Is_Typed (S.Body_Table) then
            declare
               Encoder : Sink := (Pos => 0, Ok => True, Writing => True, Recording => False, Mark_Count => 0);
               No_Marks : Extent_Table (0 .. 0) := [No_Mark];
            begin
               if Ok and then Pos in 0 .. Pos_Cap and then Pos <= Limit - Big (Payloads (R)) then
                  Encoder.Pos := Pos;
                  Typed.Encode_Section
                    (S, Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows, Heap_Types, 0, Target,
                     No_Marks, Encoder);
                  if not Encoder.Ok or else Encoder.Pos /= Pos + Big (Payloads (R)) or else No_Marks (0).Len /= 0
                  then
                     Ok := False;
                  else
                     Pos := Encoder.Pos;
                  end if;
               else
                  Ok := False;
               end if;
            end;
         elsif Big (S.Head) < Opaques'Length then
            Put_Bytes (Target, Pos, Limit, Pool, Big (Opaques (Big (S.Head)).Content.First),
                       Big (Opaques (Big (S.Head)).Content.Len), Ok);
         else
            Ok := False;
         end if;
         Gap := Gap_Dev (R);
         if Gap /= None then
            Put_Dev (Target, Pos, Limit, Pool, Deviations, Gap, Ok);
         else
            Put_Zeros (Target, Pos, Limit, Pad_Len (Pos), Ok);
         end if;
         exit when not Ok;
      end loop;
   end Write_Data;

   procedure Write_Info
     (Sections   : Section_Table;
      Deviations : Deviation_Table;
      Pool       : Bytes;
      Files      : File_Devs;
      Shape      : Frame;
      By_Name    : Words;
      Names      : Words;
      Sec_Rels   : Words;
      Word8_Dev  : Words;
      Word16_Dev : Words;
      Target     : in out Bytes;
      Pos        : in out Big;
      Limit      : Big;
      Ok         : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Pos >= 0 and then Framed (Shape, Sections'Length)
       and then Sections'Length <= By_Name'Length and then Sections'Length <= Names'Length
       and then Sections'Length <= Sec_Rels'Length and then Sections'Length <= Word8_Dev'Length
       and then Sections'Length <= Word16_Dev'Length,
     Post => Pos >= 0
   is
      N        : constant Big := Sections'Length;
      Desc_At  : constant Big := Desc_Rel (Shape);
      Names_At : constant Big := Names_Rel (Shape, N);
      R        : Big;
      Run      : Big;
      S        : Section_Row;
   begin
      if Files (Header_Copy) /= None then
         Put_Dev (Target, Pos, Limit, Pool, Deviations, Files (Header_Copy), Ok);
      else
         Put_Earlier (Target, Pos, Limit, 0, Container.Header_Len, Ok);
      end if;
      if Files (Rules.Reserved_Words) /= None then
         Put_Dev (Target, Pos, Limit, Pool, Deviations, Files (Rules.Reserved_Words), Ok);
      else
         Put32 (Target, Pos, Limit, 0, Ok);
         Put32 (Target, Pos, Limit, 0, Ok);
         Put32 (Target, Pos, Limit, Reserved_Last_Value, Ok);
      end if;
      Put32 (Target, Pos, Limit, Block_List, Ok);
      Put32 (Target, Pos, Limit, U32 (Names_At mod 2 ** 32), Ok);
      Put32 (Target, Pos, Limit, U32 ((Shape.Blocks - 1) mod 2 ** 32), Ok);
      R := 0;
      while Ok and then R < N loop
         pragma Loop_Invariant (Pos >= 0 and then R in 0 .. N - 1);
         pragma Loop_Variant (Increases => R);
         Run := 1;
         while R + Run < N and then Sections (R + Run).Tag = Sections (R).Tag loop
            pragma Loop_Invariant (R in 0 .. N - 1 and then Run in 1 .. N - R - 1);
            pragma Loop_Variant (Increases => Run);
            Run := Run + 1;
         end loop;
         Put32 (Target, Pos, Limit, Sections (R).Tag, Ok);
         Put32 (Target, Pos, Limit, U32 ((Run - 1) mod 2 ** 32), Ok);
         Put32 (Target, Pos, Limit, U32 ((Desc_At + R * Descriptor_Size - Block_List) mod 2 ** 32), Ok);
         R := R + Run;
      end loop;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Pos >= 0);
         S := Sections (I);
         Put32 (Target, Pos, Limit, U32'Mod (S.Id), Ok);
         Put32 (Target, Pos, Limit, Names (I), Ok);
         if Word8_Dev (I) /= None then
            Put_Dev (Target, Pos, Limit, Pool, Deviations, Word8_Dev (I), Ok);
         else
            Put32 (Target, Pos, Limit, 0, Ok);
         end if;
         Put32 (Target, Pos, Limit, Sec_Rels (I), Ok);
         if Word16_Dev (I) /= None then
            Put_Dev (Target, Pos, Limit, Pool, Deviations, Word16_Dev (I), Ok);
         else
            Put32 (Target, Pos, Limit, 0, Ok);
         end if;
      end loop;
      for K in 0 .. Shape.Named - 1 loop
         pragma Loop_Invariant (Pos >= 0);
         R := Big (By_Name (K));
         if R < N then
            Put (Target, Pos, Limit, U8 (Sections (R).Name.Len mod U8_Modulus), Ok);
            Put_Bytes (Target, Pos, Limit, Pool, Big (Sections (R).Name.First), Big (Sections (R).Name.Len), Ok);
         else
            Ok := False;
         end if;
      end loop;
      if Files (Trailing_Bytes) /= None then
         Put_Dev (Target, Pos, Limit, Pool, Deviations, Files (Trailing_Bytes), Ok);
      end if;
   end Write_Info;

   procedure Write
     (File       : Rows.File_Row;
      Sections   : Section_Table;
      Deviations : Deviation_Table;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Opaques    : Opaque_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Type_Dev   : in out Lw.Words;
      Pool       : Bytes;
      Ext        : Bytes;
      Ext_At     : Words;
      Ext_Len    : Words;
      Order      : in out Words;
      By_Name    : in out Words;
      Names      : in out Words;
      Sec_Rels   : in out Words;
      Gap_Dev    : in out Words;
      Word8_Dev  : in out Words;
      Word16_Dev : in out Words;
      Payloads   : in out Words;
      Heap_Dev   : in out Words;
      Firsts     : in out Words;
      Scopes     : in out Words;
      Target     : in out Bytes;
      Files      : out File_Devs;
      Shape      : out Frame;
      Total      : out Big;
      State      : out Status)
   is
      N     : constant Big := Sections'Length;
      Fine  : Boolean;
      Large : Boolean;
      Pos   : Big;
   begin
      Total := 0;
      State := Ok;
      Files := [others => None];
      Shape := (Lead => 0, Info => 0, Blocks => 0, Named => 0, Names_Len => 0, Trailing => 0);
      if N > Ext_At'Length or else N > Ext_Len'Length or else N > Order'Length or else N > Names'Length
        or else N > By_Name'Length or else N > Sec_Rels'Length or else N > Gap_Dev'Length or else N > Word8_Dev'Length
        or else N > Word16_Dev'Length or else N > Payloads'Length or else Heaps'Length > Heap_Dev'Length
        or else N >= Firsts'Length
      then
         State := Invalid;
         return;
      end if;
      if Type_Rows'Length > Type_Dev'Length then
         State := Invalid;
         return;
      end if;
      Index_Body_Deviations (Deviations, Heaps'Length, Type_Rows'Length, Type_Dev, Heap_Dev, Fine);
      if not Fine then
         State := Invalid;
         return;
      end if;
      Measure_Payloads
        (Sections, Heaps, Records, Items, Opaques, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Pool,
         Deviations, Type_Dev, Ext_Len, Payloads, State);
      if State /= Ok then
         return;
      end if;
      Container_Layout.Lay_Out
        (Sections, Deviations, Pool, Payloads, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name, Firsts, Sec_Rels,
         Names, Shape, Large, Fine);
      if not Fine then
         State := (if Large then Too_Large else Invalid);
         return;
      end if;
      Total := Container_Spec.Total (Shape, N);
      if Total > Target'Length then
         State := Too_Small;
         return;
      end if;
      Write_Header (File, Shape, N, Files, Deviations, Pool, Target, Pos, Total, Fine);
      Write_Data
        (Sections, Deviations, Heaps, Records, Items, Opaques, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types,
         Type_Dev, Pool, Ext, Ext_At, Ext_Len, Order, Sec_Rels, Gap_Dev,
         Payloads, Heap_Dev, Scopes, Target, Pos, Total, Fine);
      if not Fine or else Pos /= Shape.Info then
         State := Invalid;
         return;
      end if;
      Write_Info
        (Sections, Deviations, Pool, Files, Shape, By_Name, Names, Sec_Rels, Word8_Dev, Word16_Dev, Target, Pos, Total,
         Fine);
      if not Fine or else Pos /= Total
        or else not Container_Layout.Image_Holds
                      (File, Sections, Deviations, Pool, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name, Firsts,
                       Sec_Rels, Payloads, Names, Shape, Target (0 .. Total - 1))
      then
         State := Invalid;
      end if;
   end Write;

   procedure Mark
     (Marks : in out Extent_Table; Count : in out Big; T : Table_Id; Row : Big; At_Offset : Big; Len : Big;
      Ok : in out Boolean)
   with
     Pre  => Count in 0 .. Marks'Length,
     Post => Count in 0 .. Marks'Length
   is
   begin
      if not Ok or else Count = Marks'Length or else Row not in 0 .. U32_Last or else At_Offset not in 0 .. U32_Last
        or else Len not in 0 .. U32_Last
      then
         Ok := False;
         return;
      end if;
      Marks (Count) := (Table => Code (T), Field => No_Field, Row => U32 (Row), Start => U32 (At_Offset), Len => U32 (Len));
      Count := Count + 1;
   end Mark;

   procedure Mark_Items
     (Rec : Record_Row; Items : Item_Table; Start : Big; Marks : in out Extent_Table; Count : in out Big;
      Ok : in out Boolean)
   with
     Pre  => Count in 0 .. Marks'Length and then Start in 0 .. U32_Last,
     Post => Count in 0 .. Marks'Length
   is
      Short : constant Boolean := Has (Rec.Form, Short_List);
      At_Item : Big := Start + (if Short then List_Items_At else List_Tag_At);
      One     : Big;
   begin
      if Rec.Extent > Max_List_Items or else Big (Rec.Value) + Big (Rec.Extent) > Items'Length then
         Ok := False;
         return;
      end if;
      for K in 0 .. Big (Rec.Extent) - 1 loop
         pragma Loop_Invariant (Count in 0 .. Marks'Length and then At_Item in 0 .. U32_Last + K * (1 + Wide_Oid_Len) + List_Items_At);
         One := (if Short then Short_Item_Len
                 elsif Items (Big (Rec.Value) + K).Kind = Code (Wide_Oid_Item) then 1 + Wide_Oid_Len
                 else Long_Item_Len);
         Mark (Marks, Count, T_Item, Big (Rec.Value) + K, At_Item, One, Ok);
         At_Item := At_Item + One;
      end loop;
   end Mark_Items;

   procedure Mark_Heap
     (Heap       : Heap_Row;
      Row        : Big;
      Body_At    : Big;
      Len        : Big;
      Length_Dev : U32;
      Records    : Record_Table;
      Items      : Item_Table;
      Scopes     : in out Words;
      Marks      : in out Extent_Table;
      Count      : in out Big;
      Ok         : in out Boolean)
   with
     Pre  => Count in 0 .. Marks'Length and then Body_At in 0 .. U32_Last and then Len >= 0,
     Post => Count in 0 .. Marks'Length
   is
      First       : constant Big := Big (Heap.Records_First);
      Last        : constant Big := First + Big (Heap.Records_Count);
      Pos         : Big;
      Scope_Count : Big := 0;
      Rec         : Record_Row;
      Open        : Record_Row;
      One         : Big;
   begin
      Mark (Marks, Count, T_Heap, Row, Body_At, Len, Ok);
      if Length_Dev /= None then
         Mark (Marks, Count, T_Deviation, Big (Length_Dev), Body_At, Length_Word, Ok);
      end if;
      if not Ok or else Last > Records'Length or else Body_At > U32_Last - Length_Word then
         Ok := False;
         return;
      end if;
      Pos := Body_At + Length_Word;
      for I in First .. Last - 1 loop
         pragma Loop_Invariant (Ok and then Count in 0 .. Marks'Length and then Pos in 0 .. U32_Last
                                and then Scope_Count in 0 .. Scopes'Length);
         while Scope_Count > 0 loop
            pragma Loop_Invariant (Pos in 0 .. U32_Last and then Scope_Count in 1 .. Scopes'Length);
            pragma Loop_Variant (Decreases => Scope_Count);
            if Big (Scopes (Scope_Count - 1)) >= Records'Length then
               Ok := False;
               return;
            end if;
            Open := Records (Big (Scopes (Scope_Count - 1)));
            exit when Big (Open.Scope_End) > I;
            Scope_Count := Scope_Count - 1;
            if not Has (Open.Form, Unclosed) then
               if Pos > U32_Last - Pair_Len then
                  Ok := False;
                  return;
               end if;
               Pos := Pos + Pair_Len;
            end if;
         end loop;
         Rec := Records (I);
         Heap_Write.Record_Len (Rec, Items, One, Ok);
         if not Ok or else One > U32_Last - Pos then
            Ok := False;
            return;
         end if;
         Mark (Marks, Count, T_Record, I, Pos, One, Ok);
         if Rec.Shape = Code (List) then
            Mark_Items (Rec, Items, Pos, Marks, Count, Ok);
         end if;
         if not Ok then
            return;
         end if;
         Pos := Pos + One;
         if Opens (Rec.Shape) then
            if Scope_Count >= Scopes'Length then
               Ok := False;
               return;
            end if;
            Scopes (Scope_Count) := U32 (I);
            Scope_Count := Scope_Count + 1;
         end if;
      end loop;
   end Mark_Heap;

   procedure Mark_Section
     (S          : Section_Row;
      Row        : Big;
      Pos        : Big;
      Len        : Big;
      External   : Boolean;
      Deviations : Deviation_Table;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Type_Dev   : Lw.Words;
      Pool       : Bytes;
      Heap_Dev   : Words;
      Scopes     : in out Words;
      Marks      : in out Extent_Table;
      Count      : in out Big;
      Ok         : in out Boolean)
   with
     Pre  => Count in 0 .. Marks'Length and then Row >= 0 and then Pos >= 0 and then Len >= 0
       and then Heaps'Length <= Heap_Dev'Length,
     Post => Count in 0 .. Marks'Length
   is
   begin
      if not Ok or else Pos > U32_Last - Word - Len then
         Ok := False;
         return;
      end if;
      Mark (Marks, Count, T_Section, Row, Pos, Word + Len, Ok);
      if External then
         null;
      elsif S.Body_Table = Code (T_Heap) then
         if Big (S.Head) >= Heaps'Length then
            Ok := False;
            return;
         end if;
         Mark_Heap
           (Heaps (Big (S.Head)), Big (S.Head), Pos + Word, Len, Heap_Dev (Big (S.Head)), Records, Items, Scopes, Marks,
            Count, Ok);
      elsif S.Body_Table = Code (T_Opaque) then
         Mark (Marks, Count, T_Opaque, Big (S.Head), Pos + Word, Len, Ok);
      elsif Typed.Is_Typed (S.Body_Table) then
         declare
            Encoder  : Sink := (Pos => 0, Ok => True, Writing => False, Recording => True, Mark_Count => Count);
            No_Bytes : Bytes (0 .. 0) := [0];
         begin
            Typed.Encode_Section
              (S, Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows, Heap_Types,
               Pos + Word, No_Bytes, Marks, Encoder);
            Count := Encoder.Mark_Count;
            Ok := Ok and then Encoder.Ok and then Encoder.Pos = Len and then No_Bytes (0) = 0;
         end;
      end if;
   end Mark_Section;

   procedure Extents
     (Sections   : Section_Table;
      Deviations : Deviation_Table;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Opaques    : Opaque_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Type_Dev   : in out Lw.Words;
      Pool       : Bytes;
      Ext_Len    : Lw.Words;
      Order      : in out Words;
      By_Name    : in out Words;
      Names      : in out Words;
      Gap_Dev    : in out Words;
      Word8_Dev  : in out Words;
      Word16_Dev : in out Words;
      Payloads   : in out Words;
      Heap_Dev   : in out Words;
      Sec_Rels   : in out Words;
      Firsts     : in out Words;
      Scopes     : in out Words;
      Marks      : in out Extent_Table;
      Mark_Count : out Big;
      State      : out Status)
   is
      N         : constant Big := Sections'Length;
      Files     : File_Devs;
      Fine      : Boolean;
      Large     : Boolean;
      Shape     : Frame;
      R         : Big;
      Info      : Big;
      Desc      : Big;
   begin
      Mark_Count := 0;
      State := Ok;
      if N > Ext_Len'Length or else N > Order'Length or else N > Names'Length or else N > By_Name'Length
        or else N > Gap_Dev'Length or else N > Word8_Dev'Length or else N > Word16_Dev'Length
        or else N > Payloads'Length or else Heaps'Length > Heap_Dev'Length or else N > Sec_Rels'Length
        or else N >= Firsts'Length
      then
         State := Invalid;
         return;
      end if;
      if Type_Rows'Length > Type_Dev'Length then
         State := Invalid;
         return;
      end if;
      Index_Body_Deviations (Deviations, Heaps'Length, Type_Rows'Length, Type_Dev, Heap_Dev, Fine);
      if not Fine then
         State := Invalid;
         return;
      end if;
      Measure_Payloads
        (Sections, Heaps, Records, Items, Opaques, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Pool,
         Deviations, Type_Dev, Ext_Len, Payloads, State);
      if State /= Ok then
         return;
      end if;
      Container_Layout.Lay_Out
        (Sections, Deviations, Pool, Payloads, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name, Firsts, Sec_Rels,
         Names, Shape, Large, Fine);
      if not Fine then
         State := (if Large then Too_Large else Invalid);
         return;
      end if;
      Mark (Marks, Mark_Count, T_File, 0, 0, Container_Spec.Total (Shape, N), Fine);
      if Files (Data_Size) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Data_Size)), Data_Size_At, Word, Fine);
      end if;
      if Files (Data_Lead) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Data_Lead)), Data_Offset,
               Dev_Len (Deviations, Files (Data_Lead)), Fine);
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Mark_Count in 0 .. Marks'Length);
         exit when not Fine;
         R := Big (Order (K));
         Mark_Section
           (Sections (R), R, Start_Of (Sec_Rels, R), Big (Payloads (R)), Ext_Len (R) /= None, Deviations, Heaps,
            Records, Items, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Type_Dev, Pool,
            Heap_Dev, Scopes, Marks, Mark_Count, Fine);
         if Gap_Dev (R) /= None then
            Mark (Marks, Mark_Count, T_Deviation, Big (Gap_Dev (R)), End_Of (Sec_Rels, Payloads, R),
                  Dev_Len (Deviations, Gap_Dev (R)), Fine);
         end if;
      end loop;
      Info := Shape.Info;
      if Files (Header_Copy) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Header_Copy)), Info, Container.Header_Len, Fine);
      end if;
      if Files (Rules.Reserved_Words) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Rules.Reserved_Words)), Info + Reserved_At, Reserved_Len,
               Fine);
      end if;
      Desc := Info + Entries + Shape.Blocks * Entry_Size;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Mark_Count in 0 .. Marks'Length);
         if Word8_Dev (I) /= None then
            Mark (Marks, Mark_Count, T_Deviation, Big (Word8_Dev (I)), Desc + I * Descriptor_Size + Descriptor_Word8_At,
                  Word, Fine);
         end if;
         if Word16_Dev (I) /= None then
            Mark (Marks, Mark_Count, T_Deviation, Big (Word16_Dev (I)),
                  Desc + I * Descriptor_Size + Descriptor_Word16_At, Word, Fine);
         end if;
      end loop;
      if Files (Trailing_Bytes) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Trailing_Bytes)), Info + Info_Size (Shape, N),
               Dev_Len (Deviations, Files (Trailing_Bytes)), Fine);
      end if;
      if not Fine then
         State := Invalid;
         return;
      end if;
      Sorting.Sort_Extents (Marks, Mark_Count);
   end Extents;

end Lw.Emit;
