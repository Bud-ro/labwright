with Lw.Graph_Ids;     use Lw.Graph_Ids;
with Lw.Graph_Query;   use Lw.Graph_Query;
with Lw.Geometry;      use Lw.Geometry;
with Lw.Node_Query;    use Lw.Node_Query;
with Lw.Node_Match;
with Lw.Node_Paths;
with Lw.Structure_Work;
with Lw.Attach;

package body Lw.Node_Build is

   Condition_Below_Tunnel : constant := 9;
   Read_From_Text_File : constant U32 := 8070;
   Type_Cast : constant U32 := 1166;

   function Ctx_Ok
     (Objects : Object_Row_Array; Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array;
      Key     : U64_Array; Order : U32_Array; Slots : Slot_Array; List_A : U32_Array; List_B : U32_Array) return Boolean
   is (Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List_A'First = 0 and then List_B'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Slots'First = 0
       and then Slots'Length = Objects'Length and then List_A'Length = Objects'Length
       and then List_B'Length = Objects'Length);

   function Variant_Of (Id : U32; Flags : U32) return U32 is
     (if Id = Read_From_Text_File then Flags and Flag_Value (Read_Lines)
      elsif Id = Type_Cast then Flags and Flag_Value (Convert_Legacy) else 0);

   function Border_Class (Class : U16) return Boolean is
     (Of_Class (Class, In_Place_Array_Node) or else Of_Class (Class, In_Place_Cluster_Node)
      or else Of_Class (Class, In_Place_Border_Node) or else Of_Class (Class, In_Place_Node));

   function Border_Kind_Of (Class : U16) return Border_Kind is
     (if Of_Class (Class, In_Place_Array_Node) then Array_Element
      elsif Of_Class (Class, In_Place_Cluster_Node) then Cluster_Member else Other_Border);

   procedure Add
     (Slots  : in out Slot_Array;
      Pend   : in out Pending_Array;
      S      : in out Build_State;
      Node   : Big;
      E      : Big;
      Role   : U8;
      Flags  : U8;
      Border : U32)
   with
     Pre  => Slots'First = 0 and then E in 0 .. Slots'Length - 1 and then Node in 0 .. Length'Last
       and then Pend'First = 0 and then S.Pending <= Pend'Length,
     Post => S.Pending <= Pend'Length and then S.Nodes = S.Nodes'Old and then S.Pairs = S.Pairs'Old
   is
      R : U8;
   begin
      if Slots (E).Owner /= None then
         return;
      end if;
      Slots (E).Owner := U32 (Node);
      if Slots (E).Border_Of = None then
         Slots (E).Border_Of := Border;
      end if;
      R := (if Slots (E).Role_Of /= No_Role then Slots (E).Role_Of else Role);
      if S.Pending = Pend'Length then
         S.Failed := True;
         return;
      end if;
      Pend (S.Pending) := (Node => U32 (Node), Holder => U32 (E), Role => R, Flags => Flags);
      S.Pending := S.Pending + 1;
   end Add;

   procedure Push_Pair (Pairs : in out Pair_Array; S : in out Build_State; A : U32; B : U32) with
     Pre  => Pairs'First = 0 and then S.Pairs <= Pairs'Length,
     Post => S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old and then S.Pending = S.Pending'Old
   is
   begin
      if S.Pairs = Pairs'Length then
         S.Failed := True;
         return;
      end if;
      Pairs (S.Pairs) := (A => A, B => B);
      S.Pairs := S.Pairs + 1;
   end Push_Pair;

   procedure Open
     (Objects : Object_Row_Array;
      Slots   : in out Slot_Array;
      Nodes   : in out Node_Row_Array;
      S       : in out Build_State;
      R       : Big;
      Kind    : Node_Kind;
      What    : U32;
      Frame   : U32;
      Row     : out Big)
   with
     Pre  => Has_Row (Objects, R) and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Nodes'First = 0 and then S.Nodes <= Nodes'Length,
     Post => S.Nodes <= Nodes'Length and then S.Pending = S.Pending'Old and then S.Pairs = S.Pairs'Old
       and then (if not S.Failed then Row in 0 .. S.Nodes - 1)
   is
   begin
      Row := 0;
      if S.Nodes = Nodes'Length then
         S.Failed := True;
         return;
      end if;
      Row := S.Nodes;
      Nodes (Row) :=
        (Object => U32 (R), Kind => Code (Kind), What => What, Variant => 0, Frame => Frame,
         Inside => Inside_Of (Objects, Slots, R), Terminals_First => 0, Terminals_Count => 0, Candidates => 0,
         Text => Empty, Path => Empty, Path_Base => Lw.Link_Paths.Code (Other_Base), Path_Parts_First => 0,
         Path_Parts_Count => 0);
      Slots (R).Node_Of := U32 (Row);
      S.Nodes := S.Nodes + 1;
   end Open;

   procedure Add_Holders
     (Objects : Object_Row_Array;
      Slots   : in out Slot_Array;
      Pend    : in out Pending_Array;
      S       : in out Build_State;
      Node    : Big;
      R       : Big)
   with
     Pre  => Has_Row (Objects, R) and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Node in 0 .. Length'Last and then Pend'First = 0 and then S.Pending <= Pend'Length,
     Post => S.Pending <= Pend'Length and then S.Nodes = S.Nodes'Old and then S.Pairs = S.Pairs'Old
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then S.Pending <= Pend'Length
                                and then S.Nodes = S.Nodes'Loop_Entry and then S.Pairs = S.Pairs'Loop_Entry);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Terminal_Holder) then
            Add (Slots, Pend, S, Node, C, Code (Plain), 0, None);
         end if;
         C := Child_End (Objects, C);
      end loop;
   end Add_Holders;

   procedure Record_Terminals
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Frames     : Frame_Row_Array;
      Slots      : in out Slot_Array;
      List_A     : in out U32_Array;
      List_B     : in out U32_Array;
      Pend       : in out Pending_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Node       : Big;
      Structure  : Big;
      Rec        : Big)
   with
     Pre                => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List_A'First = 0 and then List_B'First = 0 and then Ctx_Ok (Objects, Facts, Ref_Rows, References, Key, Order, Slots, List_A, List_B)
       and then Has_Row (Objects, Rec) and then Has_Row (Objects, Structure) and then Frames'First = 0
       and then Node in 0 .. Length'Last and then Pend'First = 0 and then Pairs'First = 0
       and then S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length,
     Post               => S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old,
     Subprogram_Variant => (Increases => Rec)
   is
      Role    : constant U8 := Role_For (Class_Of (Objects, Rec));
      Flags   : U8 := (if Auto_Indexes (Objects, Rec) then Flag (Auto_Index) else 0);
      N       : Length;
      M       : Length;
      Partner : Maybe_Row;
      Stop    : constant Big := Child_End (Objects, Rec);
      C       : Big := Rec + 1;
      L       : Maybe_Row;
      R       : Maybe_Row;
   begin
      if Role = Code (Loop_Condition) and then not Has (Objects (Rec).Flags, Stop_If_True) then
         Flags := Flags or Flag (Inverted);
      end if;
      Holders (Objects, Facts, Ref_Rows, References, Key, Order, Rec, List_A, N);
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (S.Pending <= Pend'Length and then S.Pairs = S.Pairs'Loop_Entry
                                and then S.Nodes = S.Nodes'Loop_Entry);
         L := Entry_Row (Objects, List_A, K);
         if L /= No_Row then
            Add (Slots, Pend, S, Node, L, Role, Flags, U32 (Rec));
         end if;
      end loop;
      while C < Stop loop
         pragma Loop_Invariant (C > Rec and then C < Objects'Length and then S.Pending <= Pend'Length
                                and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry);
         pragma Loop_Variant (Increases => C);
         if Has_Role (Class_Of (Objects, C)) then
            Record_Terminals
              (Objects, Facts, Ref_Rows, References, Key, Order, Frames, Slots, List_A, List_B, Pend, Pairs, S, Node,
               Structure, C);
         end if;
         C := Child_End (Objects, C);
      end loop;
      if Role /= Code (Shift_Left) then
         return;
      end if;
      Partner := Right_Partner (Objects, Facts, Ref_Rows, References, Slots, Rec);
      if Partner = No_Row then
         return;
      end if;
      Holders (Objects, Facts, Ref_Rows, References, Key, Order, Rec, List_A, N);
      Holders (Objects, Facts, Ref_Rows, References, Key, Order, Partner, List_B, M);
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (S.Pairs <= Pairs'Length and then S.Pending = S.Pending'Loop_Entry
                                and then S.Nodes = S.Nodes'Loop_Entry);
         L := Entry_Row (Objects, List_A, K);
         for J in 0 .. M - 1 loop
            pragma Loop_Invariant (S.Pairs <= Pairs'Length and then S.Pending = S.Pending'Loop_Entry
                                   and then S.Nodes = S.Nodes'Loop_Entry);
            R := Entry_Row (Objects, List_B, J);
            if L /= No_Row and then R /= No_Row
              and then Inner (Objects, Slots, Frames, Structure, L) = Inner (Objects, Slots, Frames, Structure, R)
            then
               Push_Pair (Pairs, S, U32 (L), U32 (R));
               exit;
            end if;
         end loop;
      end loop;
   end Record_Terminals;

   procedure Holder_Records
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Frames     : Frame_Row_Array;
      Slots      : in out Slot_Array;
      List_A     : in out U32_Array;
      List_B     : in out U32_Array;
      Pend       : in out Pending_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Node       : Big;
      Structure  : Big;
      Holder     : Big)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List_A'First = 0 and then List_B'First = 0 and then Ctx_Ok (Objects, Facts, Ref_Rows, References, Key, Order, Slots, List_A, List_B)
       and then Has_Row (Objects, Holder) and then Has_Row (Objects, Structure) and then Frames'First = 0
       and then Node in 0 .. Length'Last and then Pend'First = 0 and then Pairs'First = 0
       and then S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length,
     Post => S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old
   is
      Stop : constant Big := Child_End (Objects, Holder);
      C    : Big := Holder + 1;
   begin
      if not Of_Class (Class_Of (Objects, Holder), Terminal_Holder) then
         return;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > Holder and then C < Objects'Length and then S.Pending <= Pend'Length
                                and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry);
         pragma Loop_Variant (Increases => C);
         if Has_Role (Class_Of (Objects, C)) then
            Record_Terminals
              (Objects, Facts, Ref_Rows, References, Key, Order, Frames, Slots, List_A, List_B, Pend, Pairs, S, Node,
               Structure, C);
         end if;
         C := Child_End (Objects, C);
      end loop;
   end Holder_Records;

   type Side_Item is (Anchor_Item, Element_Item, Index_Item);

   function First_Child (Objects : Object_Row_Array; H : Big) return Maybe_Row is
     (if Child_End (Objects, H) > H + 1 then H + 1 else No_Row)
   with
     Pre  => Has_Row (Objects, H),
     Post => First_Child'Result = No_Row or else Has_Row (Objects, First_Child'Result);

   function Kind_Bits (Objects : Object_Row_Array; Rec : Big) return U32 is (Objects (Rec).Flags and In_Place_Kind_Mask)
   with Pre => Has_Row (Objects, Rec);

   procedure Outer_Member
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Structure  : Big;
      Rec        : Big;
      List       : in out U32_Array;
      Outer      : out Maybe_Row)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Rec)
       and then List'Length = Objects'Length,
     Post => Outer = No_Row or else Has_Row (Objects, Outer)
   is
      N : Length;
   begin
      Outer := No_Row;
      Holders (Objects, Facts, Ref_Rows, References, Key, Order, Rec, List, N);
      for K in 0 .. N - 1 loop
         if Entry_Row (Objects, List, K) /= No_Row
           and then Big (Objects (Entry_Row (Objects, List, K)).Parent) = Structure
         then
            Outer := Entry_Row (Objects, List, K);
            return;
         end if;
      end loop;
   end Outer_Member;

   procedure Item_Of
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Structure  : Big;
      Side       : Big;
      Which      : Side_Item;
      Wanted     : Length;
      List       : in out U32_Array;
      Item       : out Maybe_Row)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Side)
       and then List'Length = Objects'Length,
     Post => Item = No_Row or else Has_Row (Objects, Item)
   is
      Stop  : constant Big := Child_End (Objects, Side);
      H     : Big := Side + 1;
      Rec   : Maybe_Row;
      Bits  : U32;
      Outer : Maybe_Row;
      Seen  : Length := 0;
   begin
      Item := No_Row;
      while H < Stop loop
         pragma Loop_Invariant (H > Side and then H < Objects'Length and then Seen <= H - Side - 1
                                and then (Item = No_Row or else Has_Row (Objects, Item)));
         pragma Loop_Variant (Increases => H);
         if Of_Class (Class_Of (Objects, H), Terminal_Holder) then
            Rec := First_Child (Objects, H);
            if Rec /= No_Row then
               Bits := Kind_Bits (Objects, Rec);
               if Bits = 0 then
                  if Which = Element_Item then
                     if Seen = Wanted then
                        Item := H;
                        return;
                     end if;
                     Seen := Seen + 1;
                  end if;
               elsif Which /= Element_Item then
                  Outer_Member (Objects, Facts, Ref_Rows, References, Key, Order, Structure, Rec, List, Outer);
                  if Outer /= No_Row then
                     if Which = Anchor_Item and then Bits = In_Place_Array_Bits then
                        Item := Outer;
                     elsif Which = Index_Item and then Bits /= In_Place_Array_Bits then
                        if Seen = Wanted then
                           Item := Outer;
                           return;
                        end if;
                        Seen := Seen + 1;
                     end if;
                  end if;
               end if;
            end if;
         end if;
         H := Child_End (Objects, H);
      end loop;
   end Item_Of;

   procedure Collect_Side
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : in out Slot_Array;
      List       : in out U32_Array;
      Pend       : in out Pending_Array;
      S          : in out Build_State;
      Node       : Big;
      Structure  : Big;
      Side       : Big)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Side)
       and then Slots'First = 0 and then Slots'Length = Objects'Length and then List'Length = Objects'Length
       and then Node in 0 .. Length'Last and then Pend'First = 0 and then S.Pending <= Pend'Length,
     Post => S.Pending <= Pend'Length and then S.Nodes = S.Nodes'Old and then S.Pairs = S.Pairs'Old
   is
      Stop  : constant Big := Child_End (Objects, Side);
      H     : Big := Side + 1;
      Rec   : Maybe_Row;
      Bits  : U32;
      Outer : Maybe_Row;
   begin
      while H < Stop loop
         pragma Loop_Invariant (H > Side and then H < Objects'Length and then S.Pending <= Pend'Length
                                and then S.Nodes = S.Nodes'Loop_Entry and then S.Pairs = S.Pairs'Loop_Entry);
         pragma Loop_Variant (Increases => H);
         if Of_Class (Class_Of (Objects, H), Terminal_Holder) then
            Rec := First_Child (Objects, H);
            if Rec /= No_Row then
               if Slots (H).Border_Of = None then
                  Slots (H).Border_Of := U32 (Rec);
               end if;
               Bits := Kind_Bits (Objects, Rec);
               if Bits = 0 then
                  Slots (H).Role_Of := Code (In_Place_Element);
               else
                  Outer_Member (Objects, Facts, Ref_Rows, References, Key, Order, Structure, Rec, List, Outer);
                  if Outer /= No_Row then
                     if Bits = In_Place_Array_Bits then
                        Slots (Side).Anchor_Of := U32 (Outer);
                        Add (Slots, Pend, S, Node, Outer, Code (In_Place_Array), 0, U32 (Rec));
                     else
                        Add (Slots, Pend, S, Node, Outer, Code (In_Place_Index), 0, U32 (Rec));
                     end if;
                  end if;
               end if;
            end if;
         end if;
         H := Child_End (Objects, H);
      end loop;
   end Collect_Side;

   function Is_Side (Objects : Object_Row_Array; N : Big; Class : Graph_Class; Left : Boolean) return Boolean is
     (Of_Class (Class_Of (Objects, N), Class) and then Has (Objects (N).Flags, In_Place_Left) = Left)
   with Pre => Has_Row (Objects, N);

   function Nth_Side (Objects : Object_Row_Array; Frame : Big; Class : Graph_Class; Wanted : Length) return Maybe_Row
   with
     Pre  => Has_Row (Objects, Frame),
     Post => Nth_Side'Result = No_Row or else Has_Row (Objects, Nth_Side'Result)
   is
      Stop : constant Big := Child_End (Objects, Frame);
      N    : Big := Frame + 1;
      Seen : Length := 0;
   begin
      while N < Stop loop
         pragma Loop_Invariant (N > Frame and then N < Objects'Length and then Seen <= N - Frame - 1);
         pragma Loop_Variant (Increases => N);
         if Is_Side (Objects, N, Class, False) then
            if Seen = Wanted then
               return N;
            end if;
            Seen := Seen + 1;
         end if;
         N := Child_End (Objects, N);
      end loop;
      return No_Row;
   end Nth_Side;

   procedure Pair_Items
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      List       : in out U32_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Structure  : Big;
      Left       : Big;
      Right      : Big;
      Which      : Side_Item)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Left)
       and then Has_Row (Objects, Right) and then List'Length = Objects'Length and then Pairs'First = 0
       and then S.Pairs <= Pairs'Length,
     Post => S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old and then S.Pending = S.Pending'Old
   is
      A, B : Maybe_Row;
      K    : Length := 0;
   begin
      while K < Objects'Length loop
         pragma Loop_Invariant (S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry
                                and then S.Pending = S.Pending'Loop_Entry);
         pragma Loop_Variant (Increases => K);
         Item_Of (Objects, Facts, Ref_Rows, References, Key, Order, Structure, Left, Which, K, List, A);
         Item_Of (Objects, Facts, Ref_Rows, References, Key, Order, Structure, Right, Which, K, List, B);
         exit when A = No_Row or else B = No_Row;
         Push_Pair (Pairs, S, U32 (A), U32 (B));
         K := (if Which = Anchor_Item then Objects'Length else K + 1);
      end loop;
   end Pair_Items;

   procedure Pair_Sides
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      List       : in out U32_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Structure  : Big;
      Frame      : Big;
      Class      : Graph_Class)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Frame)
       and then List'Length = Objects'Length and then Pairs'First = 0 and then S.Pairs <= Pairs'Length,
     Post => S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old and then S.Pending = S.Pending'Old
   is
      Stop  : constant Big := Child_End (Objects, Frame);
      N     : Big := Frame + 1;
      Seen  : Length := 0;
      Right : Maybe_Row;
   begin
      while N < Stop loop
         pragma Loop_Invariant (N > Frame and then N < Objects'Length and then Seen <= N - Frame - 1
                                and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry
                                and then S.Pending = S.Pending'Loop_Entry);
         pragma Loop_Variant (Increases => N);
         if Is_Side (Objects, N, Class, True) then
            Right := Nth_Side (Objects, Frame, Class, Seen);
            exit when Right = No_Row;
            for Which in Side_Item loop
               pragma Loop_Invariant (S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry
                                      and then S.Pending = S.Pending'Loop_Entry);
               Pair_Items (Objects, Facts, Ref_Rows, References, Key, Order, List, Pairs, S, Structure, N, Right, Which);
            end loop;
            Seen := Seen + 1;
         end if;
         N := Child_End (Objects, N);
      end loop;
   end Pair_Sides;

   procedure In_Place
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Slots      : in out Slot_Array;
      List       : in out U32_Array;
      Pend       : in out Pending_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Node       : Big;
      Structure  : Big)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Structure)
       and then Structures'First = 0 and then Frames'First = 0 and then Slots'First = 0
       and then Slots'Length = Objects'Length and then List'Length = Objects'Length
       and then Node in 0 .. Length'Last and then Pend'First = 0 and then Pairs'First = 0
       and then S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length,
     Post => S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old
   is
      Srow  : constant U32 := Slots (Structure).Structure_Of;
      First : Big;
      Frame : Big;
      Stop  : Big;
      N     : Big;
   begin
      if Srow = None or else Big (Srow) >= Structures'Length or else Structures (Big (Srow)).Frames_Count /= 1
        or else Big (Structures (Big (Srow)).Frames_First) >= Frames'Length
      then
         return;
      end if;
      First := Big (Structures (Big (Srow)).Frames_First);
      if Big (Frames (First).Object) >= Objects'Length then
         return;
      end if;
      Frame := Big (Frames (First).Object);
      Stop := Child_End (Objects, Frame);
      N := Frame + 1;
      while N < Stop loop
         pragma Loop_Invariant (N > Frame and then N < Objects'Length and then S.Pending <= Pend'Length
                                and then S.Nodes = S.Nodes'Loop_Entry and then S.Pairs = S.Pairs'Loop_Entry);
         pragma Loop_Variant (Increases => N);
         if Of_Class (Class_Of (Objects, N), In_Place_Array_Node)
           or else Of_Class (Class_Of (Objects, N), In_Place_Cluster_Node)
         then
            Collect_Side (Objects, Facts, Ref_Rows, References, Key, Order, Slots, List, Pend, S, Node, Structure, N);
         end if;
         N := Child_End (Objects, N);
      end loop;
      Pair_Sides (Objects, Facts, Ref_Rows, References, Key, Order, List, Pairs, S, Structure, Frame, In_Place_Array_Node);
      Pair_Sides
        (Objects, Facts, Ref_Rows, References, Key, Order, List, Pairs, S, Structure, Frame, In_Place_Cluster_Node);
   end In_Place;

   procedure Condition_Target
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Frames     : Frame_Row_Array;
      Slots      : Slot_Array;
      List       : in out U32_Array;
      Structure  : Big;
      At_Box     : Rect;
      Tun        : Big;
      Target     : out Maybe_Row)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Tun)
       and then Has_Row (Objects, Structure) and then Frames'First = 0 and then Slots'First = 0
       and then Slots'Length = Objects'Length and then List'Length = Objects'Length,
     Post => Target = No_Row or else Has_Row (Objects, Target)
   is
      M     : Length;
      Outer : Maybe_Row := No_Row;
      H     : Maybe_Row;
      Box   : Maybe_Rect;
   begin
      Target := No_Row;
      Holders (Objects, Facts, Ref_Rows, References, Key, Order, Tun, List, M);
      for K in 0 .. M - 1 loop
         pragma Loop_Invariant (Outer = No_Row or else Has_Row (Objects, Outer));
         H := Entry_Row (Objects, List, K);
         if H /= No_Row and then not Inner (Objects, Slots, Frames, Structure, H) then
            Outer := H;
         end if;
      end loop;
      if Outer /= No_Row and then Is_Sink (Objects, Facts, Ref_Rows, References, Key, Order, Outer) then
         return;
      end if;
      Box := Record_Box (Objects, Facts, Tun);
      if not Box.Known or else Box.Box.Left /= At_Box.Left or else Sub (At_Box.Top, Box.Box.Top) /= Condition_Below_Tunnel
      then
         return;
      end if;
      if Outer /= No_Row then
         Target := Outer;
      elsif M > 0 then
         Target := Entry_Row (Objects, List, 0);
      end if;
   end Condition_Target;

   procedure Pair_Condition
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Slots      : in out Slot_Array;
      List       : in out U32_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Cond       : Big;
      Target     : Big)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Cond)
       and then Slots'First = 0 and then Slots'Length = Objects'Length and then List'Length = Objects'Length
       and then Pairs'First = 0 and then S.Pairs <= Pairs'Length and then Has_Row (Objects, Target),
     Post => S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old and then S.Pending = S.Pending'Old
   is
      N : Length;
      H : Maybe_Row;
   begin
      Holders (Objects, Facts, Ref_Rows, References, Key, Order, Cond, List, N);
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry
                                and then S.Pending = S.Pending'Loop_Entry);
         H := Entry_Row (Objects, List, K);
         if H /= No_Row then
            if Slots (H).Border_Of = None then
               Slots (H).Border_Of := U32 (Cond);
            end if;
            Push_Pair (Pairs, S, U32 (H), U32 (Target));
         end if;
      end loop;
   end Pair_Condition;

   function Member (Objects : Object_Row_Array; Structure : Big; R : Big; Class : Graph_Class) return Boolean is
     (Of_Class (Class_Of (Objects, R), Class) and then Belongs (Objects, Structure, R))
   with Pre => Has_Row (Objects, R);

   procedure Conditions
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Frames     : Frame_Row_Array;
      Slots      : in out Slot_Array;
      List_A     : in out U32_Array;
      List_B     : in out U32_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Structure  : Big)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List_A'First = 0 and then List_B'First = 0 and then Ctx_Ok (Objects, Facts, Ref_Rows, References, Key, Order, Slots, List_A, List_B)
       and then Has_Row (Objects, Structure) and then Frames'First = 0 and then Pairs'First = 0
       and then S.Pairs <= Pairs'Length,
     Post => S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old and then S.Pending = S.Pending'Old
   is
      Stop   : constant Big := Child_End (Objects, Structure);
      At_Box : Maybe_Rect;
      Target : Maybe_Row;
   begin
      for Cond in Structure + 1 .. Stop - 1 loop
         pragma Loop_Invariant (S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry
                                and then S.Pending = S.Pending'Loop_Entry);
         if Member (Objects, Structure, Cond, Tunnel_Condition) then
            At_Box := Record_Box (Objects, Facts, Cond);
            if At_Box.Known then
               for Tun in Structure + 1 .. Stop - 1 loop
                  pragma Loop_Invariant (S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry
                                         and then S.Pending = S.Pending'Loop_Entry);
                  if Member (Objects, Structure, Tun, Loop_Tunnel) then
                     Condition_Target
                       (Objects, Facts, Ref_Rows, References, Key, Order, Frames, Slots, List_B, Structure,
                        At_Box.Box, Tun, Target);
                     if Target /= No_Row then
                        Pair_Condition
                          (Objects, Facts, Ref_Rows, References, Key, Order, Slots, List_A, Pairs, S, Cond, Target);
                        exit;
                     end if;
                  end if;
               end loop;
            end if;
         end if;
      end loop;
   end Conditions;

   procedure Structure_Node
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Slots      : in out Slot_Array;
      List_A     : in out U32_Array;
      List_B     : in out U32_Array;
      Pend       : in out Pending_Array;
      Pairs      : in out Pair_Array;
      S          : in out Build_State;
      Node       : Big;
      R          : Big)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List_A'First = 0 and then List_B'First = 0 and then Ctx_Ok (Objects, Facts, Ref_Rows, References, Key, Order, Slots, List_A, List_B)
       and then Has_Row (Objects, R) and then Structures'First = 0 and then Frames'First = 0
       and then Node in 0 .. Length'Last and then Pend'First = 0 and then Pairs'First = 0
       and then S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length,
     Post => S.Pending <= Pend'Length and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Old
   is
      Stop  : constant Big := Child_End (Objects, R);
      Ch    : Big := R + 1;
      Inner : Big;
      Last  : Big;
   begin
      while Ch < Stop loop
         pragma Loop_Invariant (Ch > R and then Ch < Objects'Length and then S.Pending <= Pend'Length
                                and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry);
         pragma Loop_Variant (Increases => Ch);
         if Has_Role (Class_Of (Objects, Ch)) then
            Record_Terminals
              (Objects, Facts, Ref_Rows, References, Key, Order, Frames, Slots, List_A, List_B, Pend, Pairs, S, Node,
               R, Ch);
         elsif Of_Class (Class_Of (Objects, Ch), Sequence_Frame) then
            Last := Child_End (Objects, Ch);
            Inner := Ch + 1;
            while Inner < Last loop
               pragma Loop_Invariant (Inner > Ch and then Inner < Objects'Length and then S.Pending <= Pend'Length
                                      and then S.Pairs <= Pairs'Length and then S.Nodes = S.Nodes'Loop_Entry);
               pragma Loop_Variant (Increases => Inner);
               Holder_Records
                 (Objects, Facts, Ref_Rows, References, Key, Order, Frames, Slots, List_A, List_B, Pend, Pairs, S,
                  Node, R, Inner);
               Inner := Child_End (Objects, Inner);
            end loop;
         else
            Holder_Records
              (Objects, Facts, Ref_Rows, References, Key, Order, Frames, Slots, List_A, List_B, Pend, Pairs, S, Node,
               R, Ch);
         end if;
         Ch := Child_End (Objects, Ch);
      end loop;
      if Of_Class (Class_Of (Objects, R), Lw.Graph_Ids.In_Place) then
         In_Place
           (Objects, Facts, Ref_Rows, References, Key, Order, Structures, Frames, Slots, List_A, Pend, Pairs, S, Node,
            R);
      end if;
      Conditions (Objects, Facts, Ref_Rows, References, Key, Order, Frames, Slots, List_A, List_B, Pairs, S, R);
      Add_Holders (Objects, Slots, Pend, S, Node, R);
   end Structure_Node;

   function In_Place_Frame
     (Objects : Object_Row_Array; Slots : Slot_Array; Structures : Structure_Row_Array; Frames : Frame_Row_Array;
      R       : Big) return Boolean
   with
     Pre => Has_Row (Objects, R) and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Structures'First = 0 and then Frames'First = 0
   is
      P : constant Maybe_Row := Parent_Of (Objects, R);
      F : U32;
      T : U32;
   begin
      if P = No_Row then
         return False;
      end if;
      F := Slots (P).Frame_Of;
      if F = None or else Big (F) >= Frames'Length then
         return False;
      end if;
      T := Frames (Big (F)).Structure;
      return T /= None and then Big (T) < Structures'Length
        and then Structures (Big (T)).Kind = Lw.Structure_Work.Code (Lw.Structure_Work.In_Place);
   end In_Place_Frame;

   procedure Plain_Node
     (Sections   : Section_Array;
      Images     : Image_Row_Array;
      Link_Lists : Link_List_Row_Array;
      Links      : Link_Row_Array;
      Link_Parts : Link_Part_Row_Array;
      Texts      : Text_Array;
      Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Paths_Of   : Lw.Path_Parts.Node_Path_Array;
      Slots      : in out Slot_Array;
      Nodes      : in out Node_Row_Array;
      Pend       : in out Pending_Array;
      S          : in out Build_State;
      R          : Big;
      Frame      : U32)
   with
     Pre  => Sections'First = 0 and then Texts'First = 0 and then Records'First = 0 and then Pool'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length and then Images'First = 0 and then Link_Lists'First = 0
       and then Links'First = 0 and then Link_Parts'First = 0 and then Structures'First = 0 and then Frames'First = 0
       and then Paths_Of'First = 0 and then Paths_Of'Length = Objects'Length and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Nodes'First = 0 and then Pend'First = 0
       and then S.Nodes <= Nodes'Length and then S.Pending <= Pend'Length,
     Post => S.Nodes <= Nodes'Length and then S.Pending <= Pend'Length and then S.Pairs = S.Pairs'Old
   is
      Class      : constant U16 := Class_Of (Objects, R);
      Kind       : Node_Kind := Other_Node;
      What       : U32 := None;
      Variant    : U32 := 0;
      Candidates : Length := 0;
      M          : Lw.Node_Match.Match;
      Row        : Big;
   begin
      if Of_Class (Class, Primitive) then
         Kind := Primitive_Node;
         What := (if Facts (R).Prim_Res.Known then Facts (R).Prim_Res.Value else None);
         Variant := Variant_Of (What, Objects (R).Flags);
      elsif Is_Sub_Vi_Call (Class) then
         Kind := Sub_Vi_Node;
         M := Lw.Node_Match.Sub_Vi_Match
           (Pool, Trimmed_Label (Pool, Objects, R), Sections, Link_Lists, Links, Link_Parts, Texts);
         What := M.Link;
         Candidates := M.Candidates;
      elsif Of_Class (Class, Xnode) then
         Kind := Xnode_Node;
         What := Lw.Node_Match.Image_Row (Sections, Images, Facts (R).Image_Id.Known, Facts (R).Image_Id.Value);
      elsif Of_Class (Class, Call_Library) then
         Kind := Foreign_Call_Node;
      elsif Border_Class (Class) and then In_Place_Frame (Objects, Slots, Structures, Frames, R) then
         Kind := Border_Node;
         Variant := Code (Border_Kind_Of (Class));
      end if;
      Open (Objects, Slots, Nodes, S, R, Kind, What, Frame, Row);
      if S.Failed then
         return;
      end if;
      Nodes (Row).Variant := Variant;
      Nodes (Row).Candidates := U32 (Candidates);
      if Kind = Foreign_Call_Node then
         if Facts (R).Symbol /= None and then Big (Facts (R).Symbol) < Records'Length then
            Nodes (Row).Text :=
              (First => Records (Big (Facts (R).Symbol)).Value, Len => Records (Big (Facts (R).Symbol)).Extent);
         end if;
         Nodes (Row).Path := Lw.Node_Paths.Library_Path (Records, Pool, Facts (R).Library);
         if Nodes (Row).Path.Len /= 0 then
            Nodes (Row).Path_Base := Paths_Of (R).Base;
            Nodes (Row).Path_Parts_First := Paths_Of (R).Parts_First;
            Nodes (Row).Path_Parts_Count := Paths_Of (R).Parts_Count;
         end if;
      end if;
      Add_Holders (Objects, Slots, Pend, S, Row, R);
   end Plain_Node;

   procedure Right_Of_Index (Objects : Object_Row_Array; Facts : Facts_Array; References : Reference_Row_Array;
                             Slots : in out Slot_Array)
   with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then References'First = 0 and then Slots'First = 0 and then Slots'Length = Objects'Length
   is
      O, T : Big;
   begin
      for Ref of References loop
         if Ref.Owner /= None and then Ref.Target /= None and then Big (Ref.Owner) < Objects'Length
           and then Big (Ref.Target) < Objects'Length
         then
            O := Big (Ref.Owner);
            T := Big (Ref.Target);
            if Facts (O).Range_Of = Facts (T).Range_Of and then Of_Class (Class_Of (Objects, O), Right_Shift_Register)
              and then Of_Class (Class_Of (Objects, T), Left_Shift_Register) and then Slots (T).Right_Of = None
            then
               Slots (T).Right_Of := U32 (O);
            end if;
         end if;
      end loop;
   end Right_Of_Index;

   function Owning_Node (Objects : Object_Row_Array; Slots : Slot_Array; R : Big) return U32 with
     Pre => Has_Row (Objects, R) and then Slots'First = 0 and then Slots'Length = Objects'Length
   is
      P : Maybe_Row := R;
   begin
      while P /= No_Row loop
         pragma Loop_Invariant (P in 0 .. R);
         pragma Loop_Variant (Decreases => P);
         if Slots (P).Node_Of /= None then
            return Slots (P).Node_Of;
         end if;
         P := Parent_Of (Objects, P);
      end loop;
      return None;
   end Owning_Node;

   procedure Orphans
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      References : Reference_Row_Array;
      Slots      : in out Slot_Array;
      Pend       : in out Pending_Array;
      S          : in out Build_State)
   with
     Pre  => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then References'First = 0 and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Pend'First = 0 and then S.Pending <= Pend'Length,
     Post => S.Pending <= Pend'Length and then S.Nodes = S.Nodes'Old and then S.Pairs = S.Pairs'Old
   is
      O, H  : Big;
      Node  : U32;
      Role  : U8;
      Flags : U8;
   begin
      for Ref of References loop
         pragma Loop_Invariant (S.Pending <= Pend'Length and then S.Nodes = S.Nodes'Loop_Entry
                                and then S.Pairs = S.Pairs'Loop_Entry);
         if Ref.Kind = Ref_Value (Child_Ref) and then Ref.Owner /= None and then Ref.Target /= None
           and then Big (Ref.Owner) < Objects'Length and then Big (Ref.Target) < Objects'Length
         then
            O := Big (Ref.Owner);
            H := Big (Ref.Target);
            if Slots (H).Owner = None and then Of_Class (Class_Of (Objects, H), Terminal_Holder)
              and then not Of_Class (Class_Of (Objects, O), Signal) and then Facts (H).Range_Of = Facts (O).Range_Of
            then
               Node := Owning_Node (Objects, Slots, O);
               if Node /= None then
                  Role := Role_For (Class_Of (Objects, O));
                  Flags := (if Auto_Indexes (Objects, O) then Flag (Auto_Index) else 0);
                  Add (Slots, Pend, S, Big (Node), H, (if Role = No_Role then Code (Plain) else Role), Flags,
                       (if Role = No_Role then None else U32 (O)));
               end if;
            end if;
         end if;
      end loop;
   end Orphans;

   procedure Build
     (Sections   : Section_Array;
      Images     : Image_Row_Array;
      Link_Lists : Link_List_Row_Array;
      Links      : Link_Row_Array;
      Link_Parts : Link_Part_Row_Array;
      Texts      : Text_Array;
      Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Structures : Structure_Row_Array;
      Frames     : Frame_Row_Array;
      Paths_Of   : Lw.Path_Parts.Node_Path_Array;
      Slots      : in out Slot_Array;
      List_A     : in out U32_Array;
      List_B     : in out U32_Array;
      Nodes      : in out Node_Row_Array;
      Pend       : in out Pending_Array;
      Pairs      : in out Pair_Array;
      S          : out Build_State)
   is
      Constants_Seen : Length := 0;
      Frame          : U32;
      Row            : Big;
      Class          : U16;
      P              : Maybe_Row;
   begin
      S := (Nodes => 0, Pending => 0, Pairs => 0, Failed => False);
      Right_Of_Index (Objects, Facts, References, Slots);
      for R in Objects'Range loop
         pragma Loop_Invariant (Room (S, Nodes, Pend, Pairs) and then Constants_Seen <= R);
         if In_Diagram (Objects, R) then
            Class := Class_Of (Objects, R);
            Frame := Frame_Above (Objects, Slots, R);
            if Of_Class (Class, Panel_Terminal) then
               Open (Objects, Slots, Nodes, S, R, Panel_Terminal_Node, None, Frame, Row);
               exit when S.Failed;
               Add (Slots, Pend, S, Row, R, Code (Plain), 0, None);
            elsif Of_Class (Class, Constant_Node) then
               Open (Objects, Slots, Nodes, S, R, Constant_Kind, U32 (Constants_Seen), Frame, Row);
               exit when S.Failed;
               Constants_Seen := Constants_Seen + 1;
               P := Parent_Of (Objects, R);
               if P /= No_Row and then Lw.Attach.Endpoint_Constant (Objects, P) = R then
                  Add (Slots, Pend, S, Row, P, Code (Plain), 0, None);
               end if;
            elsif Slots (R).Structure_Of /= None then
               Open (Objects, Slots, Nodes, S, R, Structure_Node, Slots (R).Structure_Of, Frame, Row);
               exit when S.Failed;
               Structure_Node
                 (Objects, Facts, Ref_Rows, References, Key, Order, Structures, Frames, Slots, List_A, List_B, Pend,
                  Pairs, S, Row, R);
            elsif Role_Of (Objects, R) = Code (Node_Role) then
               Plain_Node
                 (Sections, Images, Link_Lists, Links, Link_Parts, Texts, Records, Pool, Objects, Facts, Structures,
                  Frames, Paths_Of, Slots, Nodes, Pend, S, R, Frame);
            end if;
            exit when S.Failed;
         end if;
      end loop;
      if not S.Failed then
         Orphans (Objects, Facts, References, Slots, Pend, S);
      end if;
   end Build;

end Lw.Node_Build;
