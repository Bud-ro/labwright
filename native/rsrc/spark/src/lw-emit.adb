with Lw.Rules;      use Lw.Rules;
with Lw.Container;  use Lw.Container;
with Lw.Cursor;     use Lw.Cursor;
with Lw.Heap_Write;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Sorting;
with Lw.Type_Write; use Lw.Type_Write;
with Lw.Typed;

package body Lw.Emit is

   type File_Devs is array (File_Rule) of U32;

   No_Mark : constant Extent_Row := (Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0);

   Max_Name : constant := 255;

   procedure Index_Deviations
     (Deviations : Deviation_Table;
      Sections   : Big;
      Heaps      : Big;
      Types      : Big;
      Type_Dev   : in out Lw.Words;
      Gap_Dev    : in out Words;
      Word8_Dev  : in out Words;
      Word16_Dev : in out Words;
      Heap_Dev   : in out Words;
      Files      : out File_Devs;
      Ok         : out Boolean)
   with
     Pre => Sections in 0 .. Gap_Dev'Length and then Sections <= Word8_Dev'Length
       and then Sections <= Word16_Dev'Length and then Heaps in 0 .. Heap_Dev'Length
       and then Types in 0 .. Type_Dev'Length
   is
      Dev : Deviation_Row;
      Row : Big;
   begin
      Files := [others => None];
      Ok := True;
      for R in 0 .. Sections - 1 loop
         Gap_Dev (R) := None;
         Word8_Dev (R) := None;
         Word16_Dev (R) := None;
      end loop;
      for H in 0 .. Heaps - 1 loop
         Heap_Dev (H) := None;
      end loop;
      for T in 0 .. Types - 1 loop
         Type_Dev (T) := None;
      end loop;
      for D in Deviations'Range loop
         Dev := Deviations (D);
         Row := Big (Dev.Row);
         if Is_Rule (Dev.Rule) then
            case Of_Code (Dev.Rule) is
               when Section_Gap | Descriptor_Word8 | Descriptor_Word16 =>
                  if Row >= Sections then
                     Ok := False;
                     return;
                  end if;
                  case Of_Code (Dev.Rule) is
                     when Section_Gap => Gap_Dev (Row) := U32 (D);
                     when Descriptor_Word8 => Word8_Dev (Row) := U32 (D);
                     when others => Word16_Dev (Row) := U32 (D);
                  end case;
               when Heap_Length =>
                  if Row >= Heaps then
                     Ok := False;
                     return;
                  end if;
                  Heap_Dev (Row) := U32 (D);
               when File_Rule =>
                  Files (Of_Code (Dev.Rule)) := U32 (D);
               when Type_Length =>
                  if Row < Types then
                     Type_Dev (Row) := U32 (D);
                  end if;
               when others =>
                  null;
            end case;
         end if;
      end loop;
   end Index_Deviations;

   function Dev_Span (Deviations : Deviation_Table; D : U32) return Span is
     (if Big (D) < Deviations'Length then Deviations (Big (D)).Content else Empty);

   function Dev_Len (Deviations : Deviation_Table; D : U32) return Big is
     (if D = None then 0 else Big (Dev_Span (Deviations, D).Len))
   with Post => Dev_Len'Result in 0 .. U32_Last;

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

   procedure Order_Sections
     (Sections     : Section_Table;
      Order        : in out Words;
      By_Name      : in out Words;
      Name_Offsets : in out Words;
      Named        : out Big;
      Names_Len    : out Big;
      State        : in out Status)
   with
     Pre  => Sections'Length <= Order'Length and then Sections'Length <= By_Name'Length
       and then Sections'Length <= Name_Offsets'Length,
     Post => Names_Len in 0 .. U32_Last and then Named in 0 .. Sections'Length
   is
      N    : constant Big := Sections'Length;
      Slot : Big;
      R    : Big;
      Len  : Big;
   begin
      Names_Len := 0;
      Named := 0;
      for K in 0 .. N - 1 loop
         Order (K) := None;
         By_Name (K) := None;
         Name_Offsets (K) := Unnamed;
      end loop;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Named in 0 .. I and then Names_Len = 0);
         Slot := Big (Sections (I).Data_Order);
         if Slot >= N or else Order (Slot) /= None then
            State := Invalid;
            return;
         end if;
         Order (Slot) := U32 (I);
         if Sections (I).Name_Order /= None then
            Named := Named + 1;
         end if;
      end loop;
      pragma Assert (Named in 0 .. N);
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Named in 0 .. N and then Names_Len = 0);
         if Sections (I).Name_Order /= None then
            Slot := Big (Sections (I).Name_Order);
            if Slot >= Named or else By_Name (Slot) /= None then
               State := Invalid;
               return;
            end if;
            By_Name (Slot) := U32 (I);
         end if;
      end loop;
      for K in 0 .. Named - 1 loop
         pragma Loop_Invariant (Names_Len in 0 .. U32_Last and then Named in 0 .. N);
         R := Big (By_Name (K));
         if R >= N then
            State := Invalid;
            return;
         end if;
         Len := Big (Sections (R).Name.Len);
         if Len > Max_Name or else Names_Len > U32_Last - 1 - Max_Name then
            State := Invalid;
            return;
         end if;
         Name_Offsets (R) := U32 (Names_Len);
         Names_Len := Names_Len + 1 + Len;
      end loop;
   end Order_Sections;

   type Frame is record
      Blocks    : Big;
      Named     : Big;
      Info      : Big;
      Info_Size : Big;
      Total     : Big;
   end record;

   function Framed (F : Frame; N : Big) return Boolean is
     (N in 0 .. U32_Last and then F.Blocks in 0 .. N and then F.Named in 0 .. N
      and then F.Info in Data_Offset .. U32_Last and then F.Info_Size in Entries .. U32_Last
      and then F.Total in F.Info + F.Info_Size .. U32_Last);

   procedure Lay_Out
     (Sections   : Section_Table;
      Deviations : Deviation_Table;
      Files      : File_Devs;
      Order      : Words;
      Gap_Dev    : Words;
      Payloads   : Words;
      Named      : Big;
      Names_Len  : Big;
      Shape      : out Frame;
      State      : in out Status)
   with
     Pre  => Sections'Length <= Order'Length and then Sections'Length <= Gap_Dev'Length
       and then Sections'Length <= Payloads'Length and then Named in 0 .. Sections'Length
       and then Names_Len in 0 .. U32_Last,
     Post => (if State = Ok then Framed (Shape, Sections'Length))
   is
      N      : constant Big := Sections'Length;
      Blocks : Big := 0;
      Pos    : Big;
      R      : Big;
   begin
      Shape := (Blocks => 0, Named => 0, Info => Data_Offset, Info_Size => Entries, Total => 0);
      if State /= Ok then
         return;
      end if;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Blocks in 0 .. I);
         if I = 0 or else Sections (I - 1).Tag /= Sections (I).Tag then
            Blocks := Blocks + 1;
         end if;
      end loop;
      Pos := Data_Offset + Dev_Len (Deviations, Files (Data_Lead));
      if Pos > U32_Last then
         State := Too_Large;
         return;
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Pos in Data_Offset .. U32_Last);
         R := Big (Order (K));
         if R >= N then
            State := Invalid;
            return;
         end if;
         Pos := Pos + Word + Big (Payloads (R));
         Pos := Pos + (if Gap_Dev (R) /= None then Dev_Len (Deviations, Gap_Dev (R)) else Pad_Len (Pos));
         if Pos > U32_Last then
            State := Too_Large;
            return;
         end if;
      end loop;
      Shape.Blocks := Blocks;
      Shape.Named := Named;
      Shape.Info := Pos;
      Shape.Info_Size := Entries + Blocks * Entry_Size + N * Descriptor_Size + Names_Len;
      Shape.Total := Shape.Info + Shape.Info_Size + Dev_Len (Deviations, Files (Trailing_Bytes));
      if N > U32_Last or else Shape.Info_Size > U32_Last or else Shape.Total > U32_Last then
         State := Too_Large;
      end if;
   end Lay_Out;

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
     (File : Rows.File_Row; Shape : Frame; Files : File_Devs; Deviations : Deviation_Table; Pool : Bytes;
      Target : in out Bytes; Pos : out Big; Limit : Big; Ok : in out Boolean)
   with
     Pre  => Limit <= Target'Length and then Shape.Info in Data_Offset .. U32_Last
       and then Shape.Info_Size in 0 .. U32_Last,
     Post => Pos >= 0
   is
   begin
      Pos := 0;
      Put_Bytes (Target, Pos, Limit, Magic, 0, Magic'Length, Ok);
      Put16 (Target, Pos, Limit, File.Format, Ok);
      Put32 (Target, Pos, Limit, File.Kind, Ok);
      Put32 (Target, Pos, Limit, File.Creator, Ok);
      Put32 (Target, Pos, Limit, U32 (Shape.Info), Ok);
      Put32 (Target, Pos, Limit, U32 (Shape.Info_Size), Ok);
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
      Sec_Rels   : in out Words;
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
         Sec_Rels (R) := U32 ((Pos - Data_Offset) mod 2 ** 32);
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
      Desc_At  : constant Big := Entries + Shape.Blocks * Entry_Size;
      Names_At : constant Big := Desc_At + N * Descriptor_Size;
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
      Scopes     : in out Words;
      Target     : in out Bytes;
      Total      : out Big;
      State      : out Status)
   is
      N         : constant Big := Sections'Length;
      Files     : File_Devs;
      Fine      : Boolean;
      Names_Len : Big;
      Named     : Big;
      Shape     : Frame;
      Pos       : Big;
   begin
      Total := 0;
      State := Ok;
      if N > Ext_At'Length or else N > Ext_Len'Length or else N > Order'Length or else N > Names'Length
        or else N > By_Name'Length or else N > Sec_Rels'Length or else N > Gap_Dev'Length or else N > Word8_Dev'Length
        or else N > Word16_Dev'Length or else N > Payloads'Length or else Heaps'Length > Heap_Dev'Length
      then
         State := Invalid;
         return;
      end if;
      if Type_Rows'Length > Type_Dev'Length then
         State := Invalid;
         return;
      end if;
      Index_Deviations
        (Deviations, N, Heaps'Length, Type_Rows'Length, Type_Dev, Gap_Dev, Word8_Dev, Word16_Dev, Heap_Dev, Files, Fine);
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
      Order_Sections (Sections, Order, By_Name, Names, Named, Names_Len, State);
      if State /= Ok then
         return;
      end if;
      Lay_Out (Sections, Deviations, Files, Order, Gap_Dev, Payloads, Named, Names_Len, Shape, State);
      if State /= Ok then
         return;
      end if;
      Total := Shape.Total;
      if Total > Target'Length then
         State := Too_Small;
         return;
      end if;
      Fine := True;
      Write_Header (File, Shape, Files, Deviations, Pool, Target, Pos, Total, Fine);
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
      State := (if Fine and then Pos = Total then Ok else Invalid);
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
      Scopes     : in out Words;
      Marks      : in out Extent_Table;
      Mark_Count : out Big;
      State      : out Status)
   is
      N         : constant Big := Sections'Length;
      Files     : File_Devs;
      Fine      : Boolean;
      Names_Len : Big;
      Named     : Big;
      Shape     : Frame;
      Pos       : Big;
      R         : Big;
      S         : Section_Row;
      Len       : Big;
      Info      : Big;
      Desc      : Big;
   begin
      Mark_Count := 0;
      State := Ok;
      if N > Ext_Len'Length or else N > Order'Length or else N > Names'Length or else N > By_Name'Length
        or else N > Gap_Dev'Length or else N > Word8_Dev'Length or else N > Word16_Dev'Length
        or else N > Payloads'Length or else Heaps'Length > Heap_Dev'Length
      then
         State := Invalid;
         return;
      end if;
      if Type_Rows'Length > Type_Dev'Length then
         State := Invalid;
         return;
      end if;
      Index_Deviations
        (Deviations, N, Heaps'Length, Type_Rows'Length, Type_Dev, Gap_Dev, Word8_Dev, Word16_Dev, Heap_Dev, Files, Fine);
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
      Order_Sections (Sections, Order, By_Name, Names, Named, Names_Len, State);
      if State /= Ok then
         return;
      end if;
      Lay_Out (Sections, Deviations, Files, Order, Gap_Dev, Payloads, Named, Names_Len, Shape, State);
      if State /= Ok then
         return;
      end if;
      Mark (Marks, Mark_Count, T_File, 0, 0, Shape.Total, Fine);
      if Files (Data_Size) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Data_Size)), Data_Size_At, Word, Fine);
      end if;
      Pos := Data_Offset;
      if Files (Data_Lead) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Data_Lead)), Pos, Dev_Len (Deviations, Files (Data_Lead)),
               Fine);
         Pos := Pos + Dev_Len (Deviations, Files (Data_Lead));
      end if;
      if Pos > U32_Last then
         State := Invalid;
         return;
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Mark_Count in 0 .. Marks'Length and then Pos in 0 .. U32_Last);
         exit when not Fine;
         R := Big (Order (K));
         if R >= N then
            State := Invalid;
            return;
         end if;
         S := Sections (R);
         Len := Big (Payloads (R));
         if Pos > U32_Last - Word - Len then
            State := Invalid;
            return;
         end if;
         Mark (Marks, Mark_Count, T_Section, R, Pos, Word + Len, Fine);
         if Ext_Len (R) /= None then
            null;
         elsif S.Body_Table = Code (T_Heap) then
            if Big (S.Head) >= Heaps'Length then
               State := Invalid;
               return;
            end if;
            Mark_Heap
              (Heaps (Big (S.Head)), Big (S.Head), Pos + Word, Len, Heap_Dev (Big (S.Head)), Records, Items, Scopes,
               Marks, Mark_Count, Fine);
         elsif S.Body_Table = Code (T_Opaque) then
            Mark (Marks, Mark_Count, T_Opaque, Big (S.Head), Pos + Word, Len, Fine);
         elsif Typed.Is_Typed (S.Body_Table) then
            declare
               Encoder : Sink := (Pos => 0, Ok => True, Writing => False, Recording => True, Mark_Count => Mark_Count);
               No_Bytes : Bytes (0 .. 0) := [0];
            begin
               Typed.Encode_Section
                 (S, Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows, Heap_Types, Pos + Word,
                  No_Bytes, Marks, Encoder);
               Mark_Count := Encoder.Mark_Count;
               Fine := Fine and then Encoder.Ok and then Encoder.Pos = Len and then No_Bytes (0) = 0;
            end;
         end if;
         Pos := Pos + Word + Len;
         if Gap_Dev (R) /= None then
            Mark (Marks, Mark_Count, T_Deviation, Big (Gap_Dev (R)), Pos, Dev_Len (Deviations, Gap_Dev (R)), Fine);
            Pos := Pos + Dev_Len (Deviations, Gap_Dev (R));
         else
            Pos := Pos + Pad_Len (Pos);
         end if;
         if Pos > U32_Last then
            State := Invalid;
            return;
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
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Trailing_Bytes)), Info + Shape.Info_Size,
               Dev_Len (Deviations, Files (Trailing_Bytes)), Fine);
      end if;
      if not Fine then
         State := Invalid;
         return;
      end if;
      Sorting.Sort_Extents (Marks, Mark_Count);
   end Extents;

end Lw.Emit;
