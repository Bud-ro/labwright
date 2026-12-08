with Lw.Octets;           use Lw.Octets;
with Lw.Rules;
with Lw.Maps;
with Lw.Row_Places;       use Lw.Row_Places;
with Lw.Icon_Edits;

package body Lw.Variants is

   Word_Len      : constant := 4;
   Head_Len      : constant := 2 * Word_Len;
   Min_Attribute : constant := 2 * Word_Len;
   Max_Top       : constant := 1;
   Own_Level     : constant := 1;

   Tab             : constant U8 := 16#09#;
   Line_Feed       : constant U8 := 16#0a#;
   Carriage_Return : constant U8 := 16#0d#;
   First_Printable : constant U8 := 16#20#;

   function Is_Text (Data : Byte_Array; From : Big; To : Big) return Boolean with
     Pre => Data'First = 0 and then From in 0 .. To and then To <= Data'Length
   is
   begin
      for K in From .. To - 1 loop
         if Data (K) < First_Printable and then Data (K) /= Tab and then Data (K) /= Line_Feed
           and then Data (K) /= Carriage_Return
         then
            return False;
         end if;
      end loop;
      return True;
   end Is_Text;

   procedure Note_Deviations
     (Mark       : Tables;
      Counts     : Tables;
      Deviations : Deviation_Array;
      Type_Dev   : in out U32_Array;
      Noted      : out Boolean)
   with
     Pre => Deviations'First = 0 and then Type_Dev'First = 0 and then Counts.Deviation_Count <= Deviations'Length
   is
   begin
      Noted := False;
      if Counts.Type_Count > Type_Dev'Length then
         return;
      end if;
      for T in Mark.Type_Count .. Counts.Type_Count - 1 loop
         Type_Dev (T) := None;
      end loop;
      for D in Mark.Deviation_Count .. Counts.Deviation_Count - 1 loop
         if Deviations (D).Rule = Lw.Rules.Code (Lw.Rules.Type_Length) and then Big (Deviations (D).Row) < Counts.Type_Count
           and then Big (Deviations (D).Row) >= Mark.Type_Count
         then
            Type_Dev (Big (Deviations (D).Row)) := U32 (D);
         end if;
      end loop;
      Noted := True;
   end Note_Deviations;

   type Own is record
      Saved      : U32;
      Pool_Row   : Big;
      Types      : Scope;
      Value_Row  : Big;
      Has_Value  : Boolean;
   end record;

   procedure Own_Pool
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Section    : U32;
      Start      : Big;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      O          : out Own;
      At_Pos     : out Big;
      Done       : out Boolean)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length and then Pool_Count <= Pools'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Pool_Count <= Pools'Length and then At_Pos in Start .. Data'Length
       and then W.F = W'Old.F
       and then (if Done then W.State = Ok and then O.Pool_Row in 0 .. U32_Last and then O.Value_Row in 0 .. U32_Last)
   is
      Count     : U32;
      Top       : U32;
      Index     : U32;
      After     : Big;
      Found     : Boolean;
      Noted     : Boolean;
      Run       : Fault_State;
      Mark      : constant Tables := W.Counts;
      Top_First : Big;
   begin
      Done := False;
      O := (Saved => 0, Pool_Row => 0, Types => No_Scope, Value_Row => 0, Has_Value => False);
      At_Pos := Start;
      if Start > Data'Length - Head_Len then
         return;
      end if;
      O.Saved := Be32 (Data, Start);
      if not At_Least (Version_Of (O.Saved), Variant_First) then
         return;
      end if;
      Count := Be32 (Data, Start + Word_Len);
      W.Counts.Pending_Count := 0;
      Decode_Run
        (Data, C.Base, Flattened_Properties, Start + Head_Len, Big (Count), Types, Words, Texts, Deviations, Pend_Row,
         Pend_At, Pend_End, W.Counts, After, Run, W.State);
      if W.State /= Ok or else Run.Failed or else After < Start then
         return;
      end if;
      At_Pos := After;
      Decode_Bases
        (Data, C.Base, Flattened_Properties, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, W.Counts, Run,
         W.State);
      if W.State /= Ok or else Run.Failed or else W.Counts.Type_Count < Mark.Type_Count + Big (Count) then
         return;
      end if;
      Note_Deviations (Mark, W.Counts, Deviations, Type_Dev, Noted);
      if not Noted then
         W.State := No_Room;
         return;
      end if;
      Lw.Maps.Canonical (Data, At_Pos, Top, After, Found);
      if not Found or else Top > Max_Top then
         return;
      end if;
      At_Pos := After;
      Top_First := W.Counts.Word_Count;
      O.Types := (First => Mark.Type_Count, Count => Big (Count));
      for K in 1 .. Big (Top) loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then W.State = Ok and then W.F = W'Loop_Entry.F
                                and then At_Pos in Start .. Data'Length and then O.Value_Row in 0 .. U32_Last
                                and then Top_First <= W.Counts.Word_Count);
         Lw.Maps.Canonical (Data, At_Pos, Index, After, Found);
         if not Found or else Index >= Count or else Mark.Type_Count + Big (Index) > U32_Last then
            return;
         end if;
         At_Pos := After;
         if W.Counts.Word_Count >= Words'Length then
            W.State := No_Room;
            return;
         end if;
         Words (W.Counts.Word_Count) := (Value => Index);
         W.Counts.Word_Count := W.Counts.Word_Count + 1;
         O.Value_Row := Mark.Type_Count + Big (Index);
         O.Has_Value := True;
      end loop;
      if Pool_Count >= Pools'Length then
         W.State := No_Room;
         return;
      end if;
      Pools (Pool_Count) :=
        (Section      => Section,
         Types_First  => U32 (Mark.Type_Count),
         Types_Count  => Count,
         Nested_Count => U32 (W.Counts.Type_Count - Mark.Type_Count - Big (Count)),
         Top_First    => U32 (Top_First),
         Top_Count    => Top,
         Grammar      => Code (Variant_Grammar));
      O.Pool_Row := Pool_Count;
      Pool_Count := Pool_Count + 1;
      Done := O.Value_Row in 0 .. U32_Last;
   end Own_Pool;

   procedure Place_Value
     (C       : Context;
      W       : in out Walk;
      Data    : Byte_Array;
      Words   : in out Word_Array;
      Texts   : in out Text_Array;
      Store   : in out Byte_Array;
      Where   : in out Region_Map;
      Icon    : Boolean;
      Text    : Boolean;
      Data_At : Big;
      Stop    : Big;
      Image   : in out Row_Image)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Data'Length <= U32_Last - C.Base and then Data_At in 0 .. Stop and then Stop <= Data'Length and then (if not Text then Stop - Data_At >= Word_Len)
       and then W.Counts.Word_Count <= Words'Length and then W.Counts.Text_Count <= Texts'Length,
     Post => W.Counts.Word_Count <= Words'Length and then W.Counts.Text_Count <= Texts'Length
       and then W.Counts.Type_Count = W'Old.Counts.Type_Count
       and then W.Counts.Deviation_Count = W'Old.Counts.Deviation_Count
       and then W.Counts.Pending_Count = W'Old.Counts.Pending_Count and then W.F = W'Old.F
   is
      Data_Stop : Big := Stop;
      Edit_Row  : Big;
      Edited    : Boolean := False;
      Room      : Boolean;
   begin
      Set_Rows (Image, T_Variant, Variant_Slot (F_Edits), Count (Where, T_Icon_Edit), 0);
      if not Text then
         Data_Stop := Data_At + Word_Len;
         if Icon then
            Lw.Icon_Edits.Frame
              (Data, C.Base, Data_Stop, Stop, Words, W.Counts.Word_Count, Texts, W.Counts.Text_Count, Store, Where,
               Edit_Row, Edited, Room);
            if not Room then
               W.State := No_Room;
            elsif Edited then
               Set_Rows (Image, T_Variant, Variant_Slot (F_Edits), Edit_Row, 1);
            end if;
         end if;
         if not Edited then
            Set_Span_Field
              (Image, T_Variant, Variant_Slot (F_Classed), (First => U32 (C.Base + Data_Stop), Len => U32 (Stop - Data_Stop)));
         end if;
      end if;
      Set_Span_Field
        (Image, T_Variant, Variant_Slot (F_Data), (First => U32 (C.Base + Data_At), Len => U32 (Data_Stop - Data_At)));
   end Place_Value;

   procedure Frame_Body
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Section    : U32;
      Start      : Big;
      Name       : Span;
      Icon       : Boolean;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Finish     : out Big;
      Attributes : out U32;
      Done       : out Boolean)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length and then Pool_Count <= Pools'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Pool_Count <= Pools'Length and then Finish in Start .. Data'Length
       and then (if Done then Ready (W))
   is
      Row    : Big;
      O      : Own;
      At_Pos : Big;
      Data_At : Big;
      Value_Stop : Big;
      Binary : Boolean;
      Pooled : Boolean;
      Image  : Row_Image;
      Added  : Boolean;
   begin
      Finish := Start;
      Attributes := 0;
      Done := False;
      Own_Pool
        (C, W, Data, Section, Start, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools,
         Pool_Count, O, At_Pos, Pooled);
      if not Pooled then
         return;
      end if;
      Data_At := At_Pos;
      if O.Has_Value then
         Value_End
           (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, O.Types, O.Value_Row, At_Pos,
            Own_Level, At_Pos);
         if not Ready (W) or else At_Pos < Data_At then
            return;
         end if;
      end if;
      if At_Pos > Data'Length - Word_Len then
         return;
      end if;
      Attributes := Be32 (Data, At_Pos);
      At_Pos := At_Pos + Word_Len;
      if Big (Attributes) > (Data'Length - At_Pos) / Min_Attribute then
         return;
      end if;
      Row := Count (Where, T_Variant);
      Image := Blank_Of (T_Variant, Section, 0);
      Set_Field (Image, T_Variant, Variant_Slot (F_Version), O.Saved);
      Set_Rows (Image, T_Variant, Variant_Slot (F_Pool), O.Pool_Row, 1);
      Set_Span_Field (Image, T_Variant, Variant_Slot (F_Name), Name);
      Value_Stop := At_Pos - Word_Len;
      Binary := O.Has_Value and then O.Value_Row < Types'Length and then Types (O.Value_Row).Code = Code_Value (String_Code)
        and then Value_Stop - Data_At >= Word_Len and then not Is_Text (Data, Data_At + Word_Len, Value_Stop);
      Place_Value
        (C, W, Data, Words, Texts, Store, Where, Icon and then Name.Len = 0, not Binary, Data_At, Value_Stop, Image);
      if W.State /= Ok then
         return;
      end if;
      Set_Rows (Image, T_Variant, Variant_Slot (F_Attributes), Row + 1, Big (Attributes));
      Append (Store, Where, T_Variant, Image, Added);
      if not Added then
         W.State := No_Room;
         return;
      end if;
      Finish := At_Pos;
      Done := True;
   end Frame_Body;

   procedure Decode
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Section    : U32;
      Start      : Big;
      Whole      : Boolean;
      Icon       : Boolean;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Finish     : out Big;
      Framed     : out Boolean)
   is
      Mark       : constant Tables := W.Counts;
      Pools_0    : constant Length := Pool_Count;
      Variants_0 : constant Length := Count (Where, T_Variant);
      Edits_0    : constant Length := Count (Where, T_Icon_Edit);
      Layers_0   : constant Length := Count (Where, T_Icon_Layer);
      Saved_F    : constant Fault_State := W.F;
      At_Pos     : Big;
      After      : Big;
      Attributes : U32;
      Inner      : U32;
      Len        : U32;
      Done       : Boolean;
   begin
      Row := 0;
      Finish := Start;
      Framed := False;
      Frame_Body
        (C, W, Data, Pool, Section, Start, Empty, Icon, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev,
         Pools, Pool_Count, Store, Where, At_Pos, Attributes, Done);
      if Done then
         for K in 1 .. Big (Attributes) loop
            pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                   and then Ready (W) and then Done and then At_Pos in Start .. Data'Length
                                   and then Pool_Count <= Pools'Length);
            Done := False;
            if At_Pos <= Data'Length - Word_Len then
               Len := Be32 (Data, At_Pos);
               if Big (Len) <= Data'Length - At_Pos - Word_Len then
                  Frame_Body
                    (C, W, Data, Pool, Section, At_Pos + Word_Len + Big (Len),
                     (First => U32 (C.Base + At_Pos + Word_Len), Len => Len), False, Types, Words, Texts, Deviations, Pend_Row,
                     Pend_At, Pend_End, Type_Dev, Pools, Pool_Count, Store, Where, After, Inner, Done);
                  Done := Done and then Inner = 0;
                  if Done then
                     At_Pos := After;
                  end if;
               end if;
            end if;
            exit when not Done;
         end loop;
      end if;
      if Done and then (not Whole or else At_Pos = Data'Length) then
         Row := Variants_0;
         Finish := At_Pos;
         Framed := True;
         return;
      end if;
      W.Counts := Mark;
      Pool_Count := Pools_0;
      if Variants_0 <= Count (Where, T_Variant) then
         Truncate (Where, T_Variant, Variants_0);
      end if;
      if Edits_0 <= Count (Where, T_Icon_Edit) then
         Truncate (Where, T_Icon_Edit, Edits_0);
      end if;
      if Layers_0 <= Count (Where, T_Icon_Layer) then
         Truncate (Where, T_Icon_Layer, Layers_0);
      end if;
      if W.State = Ok then
         W.F := Saved_F;
      end if;
   end Decode;

   procedure Decode_Section
     (Data       : Byte_Array;
      Pool       : Byte_Array;
      Base       : Length;
      Section    : U32;
      Version    : U32;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      Counts     : in out Tables;
      Steps      : in out Step_Count;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Result     : out Outcome)
   is
      C      : constant Context :=
        (Base      => Base,
         Saved     => Version_Of (Version),
         Pooled    => No_Scope,
         Top_Known => False,
         Top_First => 0,
         Top_Count => 0,
         Flattened => True);
      W      : Walk := (Steps => Steps, F => (Failed => False, At_Pos => 0), Counts => Counts, State => Ok);
      Finish : Big;
      Framed : Boolean;
   begin
      Decode
        (C, W, Data, Pool, Section, 0, True, False, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev,
         Pools, Pool_Count, Store, Where, Row, Finish, Framed);
      Counts := W.Counts;
      Steps := W.Steps;
      Result := (if W.State /= Ok then No_Room elsif Framed and then Finish = Data'Length then Decoded else Faulted);
   end Decode_Section;

end Lw.Variants;
